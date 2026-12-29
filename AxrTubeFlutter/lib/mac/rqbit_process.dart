import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/saved_map.dart';
import '../journal/journal.dart';
import '../torrents/rqbit_host.dart';
import '../torrents/torrent_road.dart';

/// Движок торрентов на Mac: отдельная программа rqbit, она лежит внутри приложения.
class RqbitProcess extends RqbitHost {
  RqbitProcess(this._tool, this._films, this._state, this._memory, {this.onStart});

  static const _log = AppLog('Torrents');

  /// Раздаём, но не в ущерб домашней сети: 1 МБ в секунду.
  static const _upload = 1 << 20;

  /// Без VPN движку закрыта вся сеть, даже имена сайтов он спросить не может. Остаётся разговор с плеером на этом Mac.
  static const _cage =
      '(version 1)(allow default)(deny network-outbound)(allow network-outbound (remote ip "localhost:*"))';

  /// Номер процесса: система закроет его вместе с приложением.
  final void Function(int process)? onStart;
  final File _tool;
  final Directory _films, _state;
  final SavedMap _memory;
  Process? _process;

  @override
  Future<void> start(int port, String pass, String net) async {
    if (!_tool.existsSync()) throw const FileSystemException('движка торрентов в приложении нет');
    await _close();
    await _stopOld();
    _films.createSync(recursive: true);
    _state.createSync(recursive: true);
    final isClosed = net == TorrentRoad.none;
    final process = _process = await Process.start(
      isClosed ? '/usr/bin/sandbox-exec' : _tool.path,
      [
        if (isClosed) ...['-p', _cage, _tool.path],
        '--http-api-listen-addr', '127.0.0.1:$port',
        // Чужой роутер не трогаем: ни одного порта на нём не открываем.
        '--disable-upnp-port-forward',
        // Снаружи к нам всё равно не дозвониться, а занятый порт не дал бы движку запуститься.
        '--disable-tcp-listen',
        '--disable-dht-persistence',
        // Соседям по дому о своих раздачах тоже не рассказываем.
        '--disable-lsd',
        if (isClosed) '--disable-dht' else if (net != TorrentRoad.any) ...['--bind-device', net],
        '--ratelimit-upload', '$_upload',
        '-v', 'warn',
        'server', 'start',
        '--fastresume',
        '--persistence-location', _state.path,
        _films.path,
      ],
      environment: {'RQBIT_HTTP_BASIC_AUTH_USERPASS': 'axr:$pass'},
    );
    _memory['torrentProcess'] = process.pid;
    onStart?.call(process.pid);
    for (final words in [process.stdout, process.stderr]) {
      words
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) => _log.notice('rqbit: $line'));
    }
    unawaited(
      process.exitCode.then((_) {
        if (_process != process) return;
        _process = null;
        onEnd?.call();
      }),
    );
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

  /// Ждём, пока прежний уйдёт: порт у них один.
  Future<void> _close() async {
    final old = _process;
    stop();
    await old?.exitCode.timeout(
      const Duration(seconds: 3),
      onTimeout: () {
        old.kill(ProcessSignal.sigkill);
        return 0;
      },
    );
  }

  @override
  void stop() {
    final old = _process;
    _process = null;
    old?.kill();
  }
}
