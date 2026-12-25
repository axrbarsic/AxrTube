import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/device.dart';
import '../feed/video.dart';
import '../youtube/source_resolver.dart';
import 'saved_sound.dart';

typedef FindSound = Future<PlayableSource> Function(String videoId);

/// Не хватает места на телефоне.
class NoSpace implements Exception {
  const NoSpace(this.missing);
  final int missing;

  @override
  String toString() => 'Мало места: освободите ещё ${(missing / (1 << 20)).ceil()} МБ';
}

/// Новинки качаются только по безлимитной сети.
class Metered implements Exception {
  const Metered();
}

class _Changed implements Exception {
  const _Changed();
}

/// Закачка одного звука кусками: обрыв сети начатого не теряет.
class SoundDownload {
  const SoundDownload(this._folder, this._device, this._http, this._find, this._pause);

  /// Столько всегда оставляем телефону.
  static const reserve = 512 << 20;
  static const chunk = 1 << 20;
  static const _attempts = 4;

  final Directory _folder;
  final Device _device;
  final http.Client _http;
  final FindSound _find;
  final Future<void> Function(Duration) _pause;

  /// `null` — закачку отменили.
  Future<SavedSound?> save(
    Video video, {
    required bool Function() isCancelled,
    required bool Function() isFresh,
    required void Function(double part, int speed) onProgress,
  }) async {
    final clock = Stopwatch();
    var source = await _find(video.id), part = _part(source, video.id);
    var have = part.existsSync() ? part.lengthSync() : 0, failures = 0;
    int? total;
    while (total == null || have < total) {
      if (isCancelled()) {
        dropParts(video.id);
        return null;
      }
      if (isFresh() && !await _device.isUnmetered()) throw const Metered();
      final free = await _device.freeSpace(), need = reserve + ((total ?? have + chunk) - have);
      if (free < need) throw NoSpace(need - free);
      try {
        clock
          ..reset()
          ..start();
        final (bytes, size) = await _piece(source, have);
        final spent = clock.elapsedMilliseconds.clamp(1, 1 << 30);
        part.writeAsBytesSync(bytes, mode: FileMode.append, flush: true);
        have += bytes.length;
        total = size;
        failures = 0;
        onProgress(have / size, bytes.length * 1000 ~/ spent);
      } on Exception catch (error) {
        if (++failures >= _attempts) rethrow;
        // Начатое больше самого файла: качаем заново.
        if (error is _Changed) part.deleteSync();
        await _pause(Duration(seconds: 1 << failures));
        // Адрес мог устареть. Если теперь дали другую дорожку, начатое к ней не подходит.
        source = await _find(video.id);
        part = _part(source, video.id);
        have = part.existsSync() ? part.lengthSync() : 0;
        total = null;
      }
    }
    final type = source.url.queryParameters['mime'] ?? '';
    final name = '${video.id}.${type.contains('mp4') ? 'm4a' : 'webm'}';
    final file = part.renameSync('${_folder.path}/$name');
    dropParts(video.id);
    await _saveCaptions(source, video.id);
    final note = File('${_folder.path}/${video.id}.json');
    final about = {
      ...video.toMap(),
      'title': video.title.isEmpty ? source.info.title : video.title,
      'channel': video.channel.isEmpty ? source.info.channel : video.channel,
      'seconds': video.duration?.inSeconds ?? source.info.duration.inSeconds,
      'file': name,
      'size': total,
      'fresh': isFresh(),
      'savedAt': DateTime.now().millisecondsSinceEpoch,
    };
    File('${note.path}.new')
      ..writeAsStringSync(jsonEncode(about), flush: true)
      ..renameSync(note.path);
    return SavedSound.read(note) ?? (throw FileSystemException('Файл не сохранился', file.path));
  }

  /// В имени начатого файла стоит дорожка и её размер: чужое продолжение к нему не приклеится.
  File _part(PlayableSource source, String videoId) {
    final track = source.url.queryParameters;
    return File('${_folder.path}/$videoId.${track['itag']}-${track['clen']}.part');
  }

  void dropParts(String videoId) {
    for (final file in _folder.listSync().whereType<File>()) {
      if (file.path.startsWith('${_folder.path}/$videoId.') && file.path.endsWith('.part')) file.deleteSync();
    }
  }

  Future<(Uint8List, int)> _piece(PlayableSource source, int from) async {
    final answer = await _http
        .get(source.url, headers: {'User-Agent': source.agent, 'Range': 'bytes=$from-${from + chunk - 1}'})
        .timeout(const Duration(seconds: 40));
    if (answer.statusCode == 416) throw const _Changed();
    final size = int.tryParse((answer.headers['content-range'] ?? '').split('/').last);
    if (answer.statusCode != 206 || size == null || answer.bodyBytes.isEmpty) {
      throw HttpException('Сервер не отдал звук (${answer.statusCode})');
    }
    return (answer.bodyBytes, size);
  }

  /// Субтитры приятны, но без них звук тоже нужен.
  Future<void> _saveCaptions(PlayableSource source, String videoId) async {
    final track = source.info.bestCaptions;
    if (track == null) return;
    try {
      final answer = await _http.get(track.url).timeout(const Duration(seconds: 20));
      if (answer.statusCode == 200) await File('${_folder.path}/$videoId.vtt').writeAsBytes(answer.bodyBytes);
    } on Exception catch (error) {
      debugPrint('Субтитры не сохранены: $error');
    }
  }
}
