import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../journal/journal.dart';
import '../torrents/rqbit_host.dart';

/// Движок торрентов на телевизоре: отдельная программа рядом с приложением. Закрылось приложение — закрывается и она.
class RqbitTv extends RqbitHost {
  RqbitTv(this._programs, this._folder);

  static const _log = AppLog('Torrents');
  static const _patience = Duration(seconds: 20);

  /// Где система разрешает лежать программам.
  final Future<String?> Function() _programs;
  final Directory _folder;
  Process? _process;

  @override
  bool get isPhone => true;

  /// Без просьбы с телефона движок не нужен.
  @override
  bool get hasWork => false;

  @override
  Future<void> start(int port, String pass, String net) async {
    await _close();
    final tool = File('${await _programs()}/libaxr_torrents_tv.so');
    if (!tool.existsSync()) throw const FileSystemException('в приложении нет движка торрентов');
    final films = Directory('${_folder.path}/films')..createSync(recursive: true);
    final state = Directory('${_folder.path}/torrents')..createSync(recursive: true);
    final process = _process = await Process.start(tool.path, [films.path, state.path, '$port', net]);
    process.stdin.writeln(pass);
    final isReady = Completer<void>();
    for (final words in [process.stdout, process.stderr]) {
      words.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen((line) {
        if (line == 'готов' && !isReady.isCompleted) return isReady.complete();
        _log.notice('rqbit: $line');
      });
    }
    unawaited(
      process.exitCode.then((code) {
        if (!isReady.isCompleted) isReady.completeError(ProcessException(tool.path, const [], 'движок закрылся', code));
        if (_process != process) return;
        _process = null;
        onEnd?.call();
      }),
    );
    await isReady.future.timeout(_patience);
  }

  /// Двое на одних файлах не уживутся: ждём, пока прежний уйдёт.
  Future<void> _close() async {
    final old = _process;
    _process = null;
    if (old == null) return;
    old.kill();
    await old.exitCode.timeout(const Duration(seconds: 3), onTimeout: () => 0);
  }

  @override
  void stop() => unawaited(_close());
}
