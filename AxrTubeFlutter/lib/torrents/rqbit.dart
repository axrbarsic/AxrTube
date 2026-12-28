import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../core/json.dart';
import '../journal/journal.dart';
import '../youtube/errors.dart';
import 'engine_rest.dart';
import 'film_pulse.dart';
import 'rqbit_host.dart';
import 'torrent.dart';
import 'torrents.dart';

/// Торренты качает движок rqbit. Слушает он только это устройство и только с паролем, который каждый запуск новый.
class Rqbit extends Torrents {
  Rqbit(this._host, {this._mayLoad = _always, this._now = DateTime.now, bool Function()? isOpen})
    : _rest = EngineRest(isOpen ?? _never) {
    _host.onEnd = () => unawaited(_ended());
  }

  static const _log = AppLog('Torrents');
  static const _patience = Duration(seconds: 20), _search = Duration(minutes: 3);
  static const _noWifi =
      'Торренты качаются только по Wi-Fi. Мобильный интернет разрешает переключатель в «Фильмах и торрентах»';

  /// Такой перерыв между секундами бывает, только если iPhone спал: соединения движка после этого мертвы.
  static const _nap = Duration(seconds: 8);

  static Future<bool> _always() async => true;

  static bool _never() => false;

  final RqbitHost _host;
  final EngineRest _rest;
  final Future<bool> Function() _mayLoad;
  final DateTime Function() _now;
  final _client = HttpClient();
  final _known = <String, Torrent>{};
  late final String _pass = () {
    final chance = Random.secure();
    return [for (var part = 0; part < 4; part++) chance.nextInt(1 << 32).toRadixString(16)].join();
  }();
  late final _header = 'Basic ${base64Encode(utf8.encode('axr:$_pass'))}';
  Timer? _timer;
  Future<void>? _starting;
  DateTime? _beat, _asked;
  int _port = 0, _silence = 0;
  bool _isUp = false, _isAsking = false, _isClosed = false;

  @override
  bool get canStream => _host.isPhone;

  @override
  List<Torrent> get all => _known.values.toList()..sort((one, other) => other.order.compareTo(one.order));

  @override
  Future<void> start() async {
    if (_host.hasWork) await _raise();
  }

  /// Порт прежний: плеер, который читал фильм до перезапуска, найдёт его там же.
  Future<void> _raise() => _starting ??= () async {
    try {
      if (_port == 0) {
        final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        _port = free.port;
        await free.close();
      }
      await _host.start(_port, _pass);
      _isUp = true;
      _rest.needed(_now());
      if (_host.isPhone) _log.notice('движок торрентов поднят');
      _silence = 0;
      _beat = _now();
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => unawaited(tick()));
    } on Exception catch (error) {
      _isUp = false;
      _port = 0;
      _log.error('движок торрентов не запустился: $error');
    } finally {
      _starting = null;
    }
  }();

  /// Движок закрылся сам: поднимаем его снова, скачанное он помнит.
  Future<void> _ended() async {
    _isUp = false;
    if (_isClosed) return;
    _log.error('rqbit закончил');
    await Future<void>.delayed(const Duration(seconds: 3));
    if (!_isClosed && !_isUp) await _raise();
  }

  /// Раз в секунду: проверить, жив ли движок, и узнать новости.
  Future<void> tick() async {
    final last = _beat, now = _beat = _now();
    if (_rest.isOn) {
      if (_rest.isAwaited && await _mayLoad()) await _raise();
      return;
    }
    if (_host.isPhone && _isUp && _starting == null) {
      final hasSlept = last != null && now.difference(last) > _nap;
      if (_rest.isDue(_known.values, now)) return _lieDown();
      if (hasSlept || _silence > 4) {
        _log.notice(hasSlept ? 'телефон спал, поднимаю движок заново' : 'движок молчит, поднимаю заново');
        await _raise();
      }
    }
    await refresh();
  }

  void _lieDown() {
    _log.notice('торренты не нужны, движок закрыт');
    _isUp = false;
    _rest.isOn = true;
    _host.stop();
    for (final torrent in _known.values) {
      torrent
        ..speed = 0
        ..peers = 0;
    }
    notifyListeners();
  }

  /// Движок отдыхал, а раздачу трогают.
  Future<void> _rouse() async {
    if (_rest.isOn) await wake();
  }

  Uri _link(String path, [Map<String, String>? query]) =>
      Uri(scheme: 'http', host: '127.0.0.1', port: _port, path: path, queryParameters: query);

  Future<Json> _ask(
    String method,
    Uri link, {
    List<int>? body,
    bool isJson = false,
    bool isQuiet = false,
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
        if (!isQuiet) _log.error('${link.path}: ${answer.statusCode}');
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
    if (!await _mayLoad()) throw const Unavailable(_noWifi);
    await wake();
    // Адреса из ссылки движок сам не читает: передаём отдельно.
    final link = what.length > 7 && what.first == 0x6d ? Uri.tryParse(utf8.decode(what, allowMalformed: true)) : null;
    final peers = link != null && link.isScheme('magnet') ? link.queryParametersAll['x.pe'] ?? const [] : const [];
    final options = {'overwrite': 'true', if (peers.isNotEmpty) 'initial_peers': peers.join(',')};
    final answer = await _ask('POST', _link('/torrents', options), body: what, patience: _search);
    final torrent = Torrent.read(answer['details'], order: answer['id'].integer ?? 0);
    if (torrent.id.isEmpty) throw const Unavailable('Эту раздачу открыть не удалось');
    if (_known[torrent.id] case final known?) return known;
    _known[torrent.id] = torrent;
    if (torrent.films.isEmpty) {
      await remove(torrent, withFiles: true);
      throw const Unavailable('В этой раздаче нет фильма');
    }
    // Ничего не качаем, пока не сказано, что смотреть: в раздаче может быть сотня серий.
    // Но докачанное прежде остаётся своим, иначе движок примет его за просмотренное и сотрёт.
    await _checked(torrent);
    _update(torrent, await _ask('GET', _link('/torrents/${torrent.id}/stats/v1')));
    await choose(torrent, torrent.wanted = {for (final file in torrent.files.where(torrent.isWhole)) file.index});
    notifyListeners();
    return torrent;
  }

  /// Сразу после запуска движку нужна секунда-другая.
  @override
  Future<void> wake() async {
    if (!_isUp) await _raise();
    _rest.needed(_now());
    for (var turn = 0; turn < 20; turn++) {
      try {
        await _ask('GET', _link('/torrents'));
        return await refresh();
      } on Exception {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    throw const Unavailable('Движок торрентов не запустился. Откройте AxrTube заново');
  }

  @override
  Future<void> choose(Torrent torrent, Set<int> files) async {
    await _rouse();
    await _checked(torrent);
    await _ask(
      'POST',
      _link('/torrents/${torrent.id}/update_only_files'),
      body: utf8.encode(jsonEncode({'only_files': files.toList()..sort()})),
      isJson: true,
    );
  }

  /// Новую раздачу движок сначала сверяет с диском и, пока не закончит, выбор файлов не принимает.
  Future<void> _checked(Torrent torrent) async {
    for (final end = _now().add(_search); _now().isBefore(end);) {
      final stats = await _ask('GET', _link('/torrents/${torrent.id}/stats/v1'));
      if (stats['state'].string != 'initializing') return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  @override
  Future<void> resume(Torrent torrent) async {
    if (_host.isPhone && !await _mayLoad()) throw const Unavailable(_noWifi);
    await _rouse();
    _asked = _now();
    if (!torrent.isLive) await _ask('POST', _link('/torrents/${torrent.id}/start')).catchError((_) => const Json(null));
  }

  @override
  Future<void> pause(Torrent torrent) async {
    await _rouse();
    await _ask('POST', _link('/torrents/${torrent.id}/pause'));
  }

  @override
  Future<void> remove(Torrent torrent, {required bool withFiles}) async {
    await _rouse();
    await _ask('POST', _link('/torrents/${torrent.id}/${withFiles ? 'delete' : 'forget'}'));
    _known.remove(torrent.id);
    _rest.forget(torrent.id);
    notifyListeners();
  }

  @override
  Uri locate(Uri address) {
    if (!address.isScheme(Torrents.scheme)) return address;
    final [torrent, file] = address.path.split('/');
    return _link('/torrents/$torrent/stream/$file').replace(userInfo: 'axr:$_pass');
  }

  Future<void> refresh() async {
    if (_isAsking || !_isUp) return;
    _isAsking = true;
    try {
      final list = (await _ask('GET', _link('/torrents')))['torrents'].list;
      final ids = {for (final one in list) ?one['info_hash'].string: one['id'].integer ?? 0};
      _known.removeWhere((id, _) => !ids.containsKey(id));
      for (final MapEntry(key: id, value: order) in ids.entries) {
        final torrent = _known[id] ??= Torrent.read(await _ask('GET', _link('/torrents/$id')), order: order);
        final stats = await _ask('GET', _link('/torrents/$id/stats/v1'));
        _update(torrent, stats);
        if (_host.isPhone) await _mind(torrent, stats);
      }
      _silence = 0;
      notifyListeners();
    } on Exception {
      // Движок ещё запускается: спросим через секунду.
      _silence++;
    } finally {
      _isAsking = false;
    }
  }

  @override
  Future<FilmPulse?> pulse(String torrent, int file) async {
    final plain = await super.pulse(torrent, file);
    if (!canStream || plain == null || !_isUp || !(_known[torrent]?.isLive ?? false)) return plain;
    try {
      return plain.told(await _ask('GET', _link('/torrents/$torrent/pulse/$file'), isQuiet: true));
    } on Exception {
      return plain;
    }
  }

  @override
  Future<TorrentWay> wayOf(String torrent) async {
    if (!canStream) return super.wayOf(torrent);
    await wake();
    final way = await _ask('GET', _link('/torrents/$torrent/way'));
    List<String> words(String name) => [for (final one in way[name].list) ?one.string];
    return (trackers: words('trackers'), peers: words('peers'));
  }

  @override
  Future<void> sweep() async {
    if (!canStream) return;
    await _rouse();
    if (!_isUp) return;
    for (final torrent in all) {
      await _ask('POST', _link('/torrents/${torrent.id}/sweep')).catchError((_) => const Json(null));
    }
    await refresh();
  }

  /// На телефоне раздача работает, только пока её качают или смотрят и есть Wi-Fi.
  Future<void> _mind(Torrent torrent, Json stats) async {
    final isDone = stats['finished'].isTrue, mayLoad = await _mayLoad();
    _rest.see(torrent.id, isDone: isDone);
    if (!mayLoad && (!isDone || stats['watched'].isTrue)) torrent.problem = 'Жду Wi-Fi';
    // Плееру нужно несколько секунд, чтобы прийти за фильмом.
    final isNew = _asked != null && _now().difference(_asked!) < _patience;
    final state = stats['state'].string, isWanted = mayLoad && (!isDone || stats['watched'].isTrue || isNew);
    if (state == 'live' && !isWanted) {
      torrent.isLive = false;
      await pause(torrent);
    } else if (state == 'paused' && isWanted) {
      await _ask('POST', _link('/torrents/${torrent.id}/start'));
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
    _host.stop();
    _client.close(force: true);
    super.dispose();
  }
}
