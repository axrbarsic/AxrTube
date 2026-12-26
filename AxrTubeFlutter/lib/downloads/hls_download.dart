import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../youtube/source_resolver.dart';
import 'hls_text.dart';
import 'media_samples.dart';
import 'mp4_file.dart';
import 'piece_stream.dart';

/// Качает дорожку потока HLS кусками и собирает из неё mp4. Прямые файлы YouTube теперь
/// обрывает на середине отказом 403, а куски потока отдаёт целиком.
class HlsDownload {
  const HlsDownload(this._folder, this._http, this._find, this._pause);

  static const _attempts = 4, _pictureHands = 4;

  /// Как часто двигать полоску и проверять, можно ли продолжать.
  static Duration step = const Duration(milliseconds: 500);

  final Directory _folder;
  final http.Client _http;
  final Future<PlayableSource> Function(String videoId) _find;
  final Future<void> Function(Duration) _pause;

  Future<HlsMaster> master(PlayableSource source) async =>
      HlsMaster.read(_text(await fetchHls(_http, source.url, source.agent)), source.url);

  /// Собранный файл или `null`, если закачку отменили. [mayGoOn] знает об отмене, сети и месте на телефоне.
  Future<File?> save(
    String videoId,
    PlayableSource source,
    HlsMaster master, {
    required HlsTrack? Function(HlsMaster master) pick,
    required Future<bool> Function(int left) mayGoOn,
    required void Function(double part, int speed) onProgress,
    required int Function() hands,
  }) async {
    var failures = 0, from = source, now = master;
    while (true) {
      try {
        final track = pick(now) ?? (throw const HttpException('YouTube не отдал дорожку'));
        return await _track(videoId, track, from.agent, mayGoOn, onProgress, hands: hands, onPiece: () => failures = 0);
      } on Exception catch (error) {
        if (error is! http.ClientException && error is! IOException && error is! FormatException) rethrow;
        if (++failures >= _attempts) rethrow;
        await _pause(Duration(seconds: 1 << failures));
        // Адреса кусков живут недолго: берём свежие и продолжаем с того же места.
        from = await _find(videoId);
        if (!from.isHls) rethrow;
        now = await this.master(from);
      }
    }
  }

  Future<File?> _track(
    String videoId,
    HlsTrack track,
    String agent,
    Future<bool> Function(int left) mayGoOn,
    void Function(double part, int speed) onProgress, {
    required int Function() hands,
    required void Function() onPiece,
  }) async {
    final pieces = HlsMaster.pieces(_text(await fetchHls(_http, track.list, agent)), track.list);
    if (pieces.isEmpty) throw const FormatException('Поток пуст');
    // Дорожка и число кусков стоят в имени: чужое продолжение к начатому не приклеится.
    final part = File('${_folder.path}/$videoId.hls-${track.name}-${pieces.length}.part');
    final film = Mp4File(part), clock = Stopwatch()..start();
    final isPicture = track.isPicture, isWide = track.codec == 'mp4a.40.5';
    Future<bool> check() {
      final average = film.count == 0 ? track.bandwidth : film.size ~/ film.count;
      return mayGoOn(average * (pieces.length - film.count));
    }

    if (film.count < pieces.length && !await check()) return null;
    final stream = PieceStream(
      pieces.sublist(film.count),
      (link) => fetchHls(_http, link, agent),
      // Куски картинки тяжёлые: четырёх рук хватает, и память не забивается.
      hands: isPicture ? () => _pictureHands : hands,
    );
    var bytes = 0;
    try {
      while (!stream.isEmpty) {
        final data = (await stream.take()).bodyBytes;
        film.add(isPicture ? await _read(data) : AacPiece.read(data, isWide: isWide));
        onPiece();
        bytes += data.length;
        // Двигать полоску и спрашивать телефон на каждом крошечном куске незачем.
        if (clock.elapsed < step && !stream.isEmpty) continue;
        onProgress(film.count / pieces.length, bytes * 1000 ~/ max(1, clock.elapsedMilliseconds));
        bytes = 0;
        clock.reset();
        if (!stream.isEmpty && !await check()) return null;
      }
    } finally {
      stream.stop();
    }
    film.finish(width: track.width, height: track.height);
    return part;
  }

  /// Разбор кадров тяжёлый: экран его ждать не должен.
  static Future<MediaPiece> _read(Uint8List data) => Isolate.run(() => FilmPiece.read(data));

  static String _text(http.Response answer) => utf8.decode(answer.bodyBytes, allowMalformed: true);
}
