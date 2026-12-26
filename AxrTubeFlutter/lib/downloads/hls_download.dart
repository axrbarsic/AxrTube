import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../youtube/source_resolver.dart';
import 'hls_text.dart';
import 'track_pull.dart';

/// Качает дорожку потока HLS кусками и собирает из неё mp4. Прямые файлы YouTube теперь
/// обрывает на середине отказом 403, а куски потока отдаёт целиком.
class HlsDownload {
  const HlsDownload(this._folder, this._http, this._find, this._pause, this._pull);

  static const _attempts = 4;

  final Directory _folder;
  final http.Client _http;
  final Future<PlayableSource> Function(String videoId) _find;
  final Future<void> Function(Duration) _pause;
  final PullTrack _pull;

  Future<HlsMaster> master(PlayableSource source) async {
    final answer = await fetchHls(_http, source.url, source.agent);
    return HlsMaster.read(utf8.decode(answer.bodyBytes, allowMalformed: true), source.url);
  }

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
        final job = TrackJob(folder: _folder.path, videoId: videoId, track: track, agent: from.agent);
        final path = await _pull(job, (step) async {
          if (step.bytes > 0) failures = 0;
          if (step.part case final part?) onProgress(part, step.speed);
          return step.part == 1 || await mayGoOn(step.left) ? hands() : 0;
        });
        return path == null ? null : File(path);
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
}
