import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../core/json.dart';
import '../core/saved_map.dart';
import '../journal/journal.dart';
import '../torrents/torrent.dart';
import '../torrents/torrents.dart';
import '../youtube/errors.dart';

/// Торренты качает отдельная программа rqbit, она лежит внутри приложения. Слушает она только этот компьютер
/// и только с паролем, который каждый запуск новый.
class Rqbit extends Torrents {
  Rqbit(this._tool, this._films, this._state, this._memory, {this.onStart});

  static const _log = AppLog('Torrents');
  static const _patience = Duration(seconds: 20), _search = Duration(minutes: 3);

  /// Раздаём, но не в ущерб домашней сети: 1 МБ в секунду.
  static const _upload = 1 << 20;

  /// Номер процесса: система закроет его вместе с приложением.
  final void Function(int process)? onStart;
  final File _tool;
  final Directory _films, _state;
  final SavedMap _memory;
  final _client = HttpClient();
  final _known = <String, Torrent>{};
  late final String _pass = () {
    final chance = Random.secure();
    return [for (var part = 0; part < 4; part++) chance.nextInt(1 << 32).toRadixString(16)].join();
  }();
  late final _header = 'Basic ${base64Encode(utf8.encode('axr:$_pass'))}';
  Process? _process;
  Timer? _timer;
  int _port = 0;
  bool _isAsking = false, _isClosed = false;

  @override
  List<Torrent> get all => _known.values.toList()..sort((one, other) => other.order.compareTo(one.order));

  @override
  Future<void> start() async {
    if (!_tool.existsSync()) return _log.error('движка торрентов в приложении нет');
    await _stopOld();
    _films.createSync(recursive: true);
    _state.createSync(recursive: true);
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _port = free.port;
    await free.close();
    final process = _process = await Process.start(
      _tool.path,
      [
        '--http-api-listen-addr', '127.0.0.1:$_port',
        // Чужой роутер не трогаем: ни одного порта на нём не открываем.
        '--disable-upnp-port-forward',
        // Снаружи к нам всё равно не дозвониться, а занятый порт не дал бы движку запуститься.
        '--disable-tcp-listen',
        '--disable-dht-persistence',
        '--ratelimit-upload', '$_upload',
        '-v', 'warn',
        'server', 'start',
        '--fastresume',
        '--persistence-location', _state.path,
        _films.path,
      ],
      environment: {'RQBIT_HTTP_BASIC_AUTH_USERPASS': 'axr:$_pass'},
    );
    _memory['torrentProcess'] = process.pid;
    onStart?.call(process.pid);
    for (final words in [process.stdout, process.stderr]) {
      words
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) => _log.notice('rqbit: $line'));
    }
    unawaited(process.exitCode.then(_ended));
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => unawaited(refresh()));
  }

  /// Движок закрылся сам: поднимаем его снова, скачанное он помнит.
  Future<void> _ended(int code) async {
    _process = null;
    if (_isClosed) return;
    _log.error('rqbit закончил: $code');
    await Future<void>.delayed(const Duration(seconds: 3));
    if (!_isClosed) await start();
  }

  /// Приложение могло упасть, а движок остаться: двое на одних файлах не уживутся.
  Future<void> _stopOld() async {
    final old = _memory['torrentProcess'];
    if (old is! int) return;
    final about = await Process.run('/bin/ps', ['-p', '$old', '-o', 'comm=']);
    if ('${about.stdout}'.trim() != _tool.path) return;
    Process.killPid(old);
    await Future<void>.delayed(const Duration(milliseconds: 800));
  }

  Uri _link(String path, [Map<String, String>? query]) =>
      Uri(scheme: 'http', host: '127.0.0.1', port: _port, path: path, queryParameters: query);

  Future<Json> _ask(
    String method,
    Uri link, {
    List<int>? body,
    bool isJson = false,
    Duration patience = _patience,
  }) async {
    Future<Json> send() async {
      final request = await _client.openUrl(method, link);
      request.headers.set(HttpHeaders.authorizationHeader, _header);
      if (isJson) request.headers.contentType = ContentType.json;
      if (body != null) {
        request.contentLength = body.length;
        request.add(body);
      }
      final answer = await request.close(), text = await utf8.decodeStream(answer);
      if (answer.statusCode != HttpStatus.ok) {
        _log.error('${link.path}: ${answer.statusCode}');
        throw const Unavailable('Эту раздачу открыть не удалось');
      }
      return Json(text.isEmpty ? null : jsonDecode(text));
    }

    return send().timeout(
      patience,
      onTimeout: () => throw const Unavailable('Раздачу никто не отдаёт. Попробуйте другую'),
    );
  }

  @override
  Future<Torrent> add(List<int> what) async {
    await _wake();
    final answer = await _ask('POST', _link('/torrents', {'overwrite': 'true'}), body: what, patience: _search);
    final torrent = Torrent.read(answer['details'], order: answer['id'].integer ?? 0);
    if (torrent.id.isEmpty) throw const Unavailable('Эту раздачу открыть не удалось');
    _known[torrent.id] = torrent;
    if (torrent.films.isEmpty) {
      await remove(torrent, withFiles: true);
      throw const Unavailable('В этой раздаче нет фильма');
    }
    notifyListeners();
    return torrent;
  }

  /// Сразу после запуска движку нужна секунда-другая.
  Future<void> _wake() async {
    for (var turn = 0; turn < 20; turn++) {
      try {
        await _ask('GET', _link('/torrents'));
        return;
      } on Exception {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    throw const Unavailable('Движок торрентов не запустился. Откройте AxrTube заново');
  }

  @override
  Future<void> choose(Torrent torrent, Set<int> files) => _ask(
    'POST',
    _link('/torrents/${torrent.id}/update_only_files'),
    body: utf8.encode(jsonEncode({'only_files': files.toList()..sort()})),
    isJson: true,
  );

  @override
  Future<void> resume(Torrent torrent) async {
    if (!torrent.isLive) await _ask('POST', _link('/torrents/${torrent.id}/start')).catchError((_) => const Json(null));
  }

  @override
  Future<void> pause(Torrent torrent) => _ask('POST', _link('/torrents/${torrent.id}/pause'));

  @override
  Future<void> remove(Torrent torrent, {required bool withFiles}) async {
    await _ask('POST', _link('/torrents/${torrent.id}/${withFiles ? 'delete' : 'forget'}'));
    _known.remove(torrent.id);
    notifyListeners();
  }

  @override
  Uri locate(Uri address) {
    if (!address.isScheme(Torrents.scheme)) return address;
    final [torrent, file] = address.path.split('/');
    return _link('/torrents/$torrent/stream/$file').replace(userInfo: 'axr:$_pass');
  }

  Future<void> refresh() async {
    if (_isAsking || _process == null) return;
    _isAsking = true;
    try {
      final list = (await _ask('GET', _link('/torrents')))['torrents'].list;
      final ids = {for (final one in list) ?one['info_hash'].string: one['id'].integer ?? 0};
      _known.removeWhere((id, _) => !ids.containsKey(id));
      for (final MapEntry(key: id, value: order) in ids.entries) {
        final torrent = _known[id] ??= Torrent.read(await _ask('GET', _link('/torrents/$id')), order: order);
        _update(torrent, await _ask('GET', _link('/torrents/$id/stats/v1')));
      }
      notifyListeners();
    } on Exception {
      // Движок ещё запускается: спросим через секунду.
    } finally {
      _isAsking = false;
    }
  }

  static void _update(Torrent torrent, Json stats) {
    final live = stats['live'];
    torrent
      ..done = [for (final part in stats['file_progress'].list) part.integer ?? 0]
      ..isLive = stats['state'].string == 'live' || stats['state'].string == 'initializing'
      ..problem = stats['error'].string
      ..speed = (live['download_speed']['mbps'].number ?? 0) * (1 << 20)
      ..peers = live.at(['snapshot', 'peer_stats', 'live']).integer ?? 0;
  }

  @override
  void dispose() {
    _isClosed = true;
    _timer?.cancel();
    _process?.kill();
    _client.close(force: true);
    super.dispose();
  }
}
