import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/device.dart';
import '../feed/video.dart';
import '../journal/journal.dart';
import '../youtube/player_info.dart';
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

/// Видео разрешено качать только по Wi-Fi, а его сейчас нет.
class WaitsForWifi implements Exception {
  const WaitsForWifi();

  @override
  String toString() => 'Видео ждёт Wi-Fi';
}

class _Changed implements Exception {
  const _Changed();
}

/// Что именно сохранить и можно ли продолжать прямо сейчас.
class DownloadOrder {
  const DownloadOrder({
    required this.video,
    required this.isCancelled,
    required this.isFresh,
    required this.onProgress,
    this.pictureSide,
    this.isWifiOnly = _never,
  });

  final Video video;
  final bool Function() isCancelled, isFresh, isWifiOnly;
  final void Function(double part, int speed) onProgress;

  /// Наибольшая меньшая сторона картинки; `null` — нужен только звук.
  final int? pictureSide;

  static bool _never() => false;
}

/// Закачка звука, а по просьбе и картинки, кусками: обрыв сети начатого не теряет.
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
  Future<SavedSound?> save(DownloadOrder order) async {
    final video = order.video, first = await _find(video.id), side = order.pictureSide;
    final picture = side == null ? null : first.info.picture(side: side);
    // Доли считаем по размерам, которые YouTube пишет в самих адресах.
    int weight(Uri? link) => int.tryParse(link?.queryParameters['clen'] ?? '') ?? 0;
    final sizes = [weight(first.url), weight(picture?.url)], all = sizes[0] + sizes[1];
    final share = picture == null || all == 0 ? 1.0 : sizes[0] / all;

    final sound = await _file(order, first, (source) => source.url, (part) => part * share);
    if (sound == null) return null;
    File? film;
    if (picture != null) {
      film = await _file(
        order,
        first,
        (source) => source.info.picture(side: side!)?.url ?? (throw const HttpException('YouTube не отдал картинку')),
        (part) => share + part * (1 - share),
      );
      if (film == null) return null;
    }
    return _finish(order, first, sound, film);
  }

  /// Один файл ролика. [link] достаёт его адрес из свежего ответа YouTube.
  Future<File?> _file(
    DownloadOrder order,
    PlayableSource source,
    Uri Function(PlayableSource source) link,
    double Function(double part) place,
  ) async {
    final id = order.video.id, clock = Stopwatch();
    var url = link(source), agent = source.agent, part = _part(url, id);
    var have = part.existsSync() ? part.lengthSync() : 0, failures = 0;
    int? total;
    while (total == null || have < total) {
      if (order.isCancelled()) {
        dropParts(id);
        return null;
      }
      if ((order.isFresh() || order.isWifiOnly()) && !await _device.isUnmetered()) {
        throw order.isFresh() ? const Metered() : const WaitsForWifi();
      }
      final free = await _device.freeSpace(), need = reserve + ((total ?? have + chunk) - have);
      if (free < need) throw NoSpace(need - free);
      try {
        clock
          ..reset()
          ..start();
        final (bytes, size) = await _piece(url, agent, have);
        final spent = clock.elapsedMilliseconds.clamp(1, 1 << 30);
        part.writeAsBytesSync(bytes, mode: FileMode.append, flush: true);
        have += bytes.length;
        total = size;
        failures = 0;
        order.onProgress(place(have / size), bytes.length * 1000 ~/ spent);
      } on Exception catch (error) {
        if (++failures >= _attempts) rethrow;
        // Начатое больше самого файла: качаем заново.
        if (error is _Changed) part.deleteSync();
        await _pause(Duration(seconds: 1 << failures));
        // Адрес мог устареть. Если теперь дали другую дорожку, начатое к ней не подходит.
        final fresh = await _find(id);
        (url, agent) = (link(fresh), fresh.agent);
        part = _part(url, id);
        have = part.existsSync() ? part.lengthSync() : 0;
        total = null;
      }
    }
    return part;
  }

  /// Запись о ролике появляется последней: без неё файлы готовыми не считаются.
  Future<SavedSound> _finish(DownloadOrder order, PlayableSource source, File sound, File? film) async {
    final video = order.video, base = '${_folder.path}/${video.id}';
    // Дорожку видно по имени начатого файла: после обрыва она могла смениться.
    final isMp4 = (File(sound.path).uri.pathSegments.last).contains('.mp4-');
    final size = sound.lengthSync(), filmSize = film?.lengthSync();
    final name = '${video.id}.${isMp4 ? 'm4a' : 'webm'}', filmName = film == null ? null : '${video.id}.film';
    sound.renameSync('${_folder.path}/$name');
    film?.renameSync('${_folder.path}/$filmName');
    dropParts(video.id);
    await _saveCaptions(source.info, video.id);
    final note = File('$base.json');
    final about = {
      ...video.toMap(),
      'title': video.title.isEmpty ? source.info.title : video.title,
      'channel': video.channel.isEmpty ? source.info.channel : video.channel,
      'seconds': video.duration?.inSeconds ?? source.info.duration.inSeconds,
      'file': name,
      'size': size,
      'film': ?filmName,
      'filmSize': ?filmSize,
      'fresh': order.isFresh(),
      'savedAt': DateTime.now().millisecondsSinceEpoch,
    };
    File('${note.path}.new')
      ..writeAsStringSync(jsonEncode(about), flush: true)
      ..renameSync(note.path);
    return SavedSound.read(note) ?? (throw FileSystemException('Файл не сохранился', note.path));
  }

  /// В имени начатого файла стоит дорожка и её размер: чужое продолжение к нему не приклеится.
  File _part(Uri link, String videoId) {
    final track = link.queryParameters, type = (track['mime'] ?? '').contains('mp4') ? 'mp4' : 'webm';
    return File('${_folder.path}/$videoId.$type-${track['itag']}-${track['clen']}.part');
  }

  void dropParts(String videoId) {
    for (final file in _folder.listSync().whereType<File>()) {
      if (file.path.startsWith('${_folder.path}/$videoId.') && file.path.endsWith('.part')) file.deleteSync();
    }
  }

  Future<(Uint8List, int)> _piece(Uri link, String agent, int from) async {
    final answer = await _http
        .get(link, headers: {'User-Agent': agent, 'Range': 'bytes=$from-${from + chunk - 1}'})
        .timeout(const Duration(seconds: 40));
    if (answer.statusCode == 416) throw const _Changed();
    final size = int.tryParse((answer.headers['content-range'] ?? '').split('/').last);
    if (answer.statusCode != 206 || size == null || answer.bodyBytes.isEmpty) {
      throw HttpException('Сервер не отдал файл (${answer.statusCode})');
    }
    return (answer.bodyBytes, size);
  }

  /// Субтитры приятны, но без них звук тоже нужен.
  Future<void> _saveCaptions(PlayerInfo info, String videoId) async {
    final track = info.bestCaptions;
    if (track == null) return;
    for (final link in [if (!track.isRussian) track.inRussian, track.url]) {
      try {
        final answer = await _http.get(link).timeout(const Duration(seconds: 20));
        if (answer.statusCode != 200) continue;
        await File('${_folder.path}/$videoId.vtt').writeAsBytes(answer.bodyBytes);
        return;
      } on Exception catch (error) {
        const AppLog('Downloads').notice('Субтитры не сохранены: $error');
      }
    }
  }
}
