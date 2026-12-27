import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/device.dart';
import '../feed/video.dart';
import '../journal/journal.dart';
import '../youtube/player_info.dart';
import '../youtube/source_resolver.dart';
import 'hls_download.dart';
import 'saved_sound.dart';
import 'track_pull.dart';

typedef FindSound = Future<PlayableSource> Function(String videoId);

/// Текст дорожки субтитров в виде WebVTT, по возможности русский.
typedef TextOf = Future<String> Function(CaptionTrack track);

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

/// Дошла очередь спросить YouTube, а он как раз просил подождать.
class Hushed implements Exception {
  const Hushed();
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
    required this.hands,
    this.mustYield = _never,
    this.rest = _noRest,
    this.pictureSide,
    this.isWifiOnly = _never,
  });

  final Video video;
  final bool Function() isCancelled, isFresh, isWifiOnly;

  /// Ролик, который слушают сейчас, ещё набирает запас: сеть нужнее ему.
  final bool Function() mustYield;

  /// Сколько запросов сразу можно этому ролику.
  final int Function() hands;

  /// Ждёт, пока человек долистает.
  final Future<void> Function() rest;
  final void Function(double part, int speed) onProgress;

  /// Наибольшая меньшая сторона картинки; `null` — нужен только звук.
  final int? pictureSide;

  static bool _never() => false;
  static Future<void> _noRest() async {}
}

/// Закачка звука, а по просьбе и картинки, кусками: обрыв сети начатого не теряет.
class SoundDownload {
  const SoundDownload(this._folder, this._device, this._http, this._find, this._pause, this._textOf, this._pull);

  /// Столько всегда оставляем телефону.
  static const reserve = 512 << 20;
  static const chunk = 1 << 20;
  static const _attempts = 4;

  final Directory _folder;
  final Device _device;
  final http.Client _http;
  final FindSound _find;
  final TextOf _textOf;
  final PullTrack _pull;
  final Future<void> Function(Duration) _pause;

  /// `null` — закачку отменили.
  Future<SavedSound?> save(DownloadOrder order) async {
    final first = await _find(order.video.id);
    return first.isHls ? _saveStream(order, first) : _saveFiles(order, first);
  }

  Future<SavedSound?> _saveStream(DownloadOrder order, PlayableSource first) async {
    final stream = HlsDownload(_folder, _http, _find, _pause, _pull), master = await stream.master(first);
    final id = order.video.id, side = order.pictureSide, picture = side == null ? null : master.picture(side: side);
    if (side != null && picture == null) throw const HttpException('YouTube не отдал картинку');
    final voice = master.sound(lightest: side == null);
    final share = picture == null || voice == null || picture.bandwidth == 0
        ? 1.0
        : (voice.bandwidth / picture.bandwidth).clamp(0.02, 0.5);
    final sound = await stream.save(
      id,
      first,
      master,
      pick: (master) => master.sound(lightest: side == null),
      mayGoOn: (left) => _mayGoOn(order, left),
      hands: order.hands,
      onProgress: (part, speed) => order.onProgress(part * share, speed),
    );
    if (sound == null || side == null) return sound == null ? null : _finish(order, first, sound, null);
    final film = await stream.save(
      id,
      first,
      master,
      pick: (master) => master.picture(side: side),
      mayGoOn: (left) => _mayGoOn(order, left),
      hands: order.hands,
      onProgress: (part, speed) => order.onProgress(share + part * (1 - share), speed),
    );
    return film == null ? null : _finish(order, first, sound, film);
  }

  /// Можно ли качать дальше: `false` — отменили, а нехватка места и неподходящая сеть останавливают исключением.
  Future<bool> _mayGoOn(DownloadOrder order, int left) async {
    while (order.mustYield() && !order.isCancelled()) {
      await _pause(const Duration(seconds: 1));
    }
    if (order.isCancelled()) {
      dropParts(order.video.id);
      return false;
    }
    if ((order.isFresh() || order.isWifiOnly()) && !await _device.isUnmetered()) {
      throw order.isFresh() ? const Metered() : const WaitsForWifi();
    }
    final free = await _device.freeSpace(), need = reserve + left;
    if (free < need) throw NoSpace(need - free);
    return true;
  }

  Future<SavedSound?> _saveFiles(DownloadOrder order, PlayableSource first) async {
    final side = order.pictureSide;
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
      if (!await _mayGoOn(order, (total ?? have + chunk) - have)) return null;
      try {
        clock
          ..reset()
          ..start();
        final (bytes, size) = await _piece(url, agent, have);
        final spent = clock.elapsedMilliseconds.clamp(1, 1 << 30);
        await part.writeAsBytes(bytes, mode: FileMode.append);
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
    await order.rest();
    final video = order.video, base = '${_folder.path}/${video.id}';
    // Дорожку видно по имени начатого файла: после обрыва она могла смениться.
    final isMp4 = !sound.uri.pathSegments.last.contains('.webm-');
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
    final fresh = await File('${note.path}.new').writeAsString(jsonEncode(about), flush: true);
    fresh.renameSync(note.path);
    return SavedSound.read(note) ?? (throw FileSystemException('Файл не сохранился', note.path));
  }

  /// В имени начатого файла стоит дорожка и её размер: чужое продолжение к нему не приклеится.
  File _part(Uri link, String videoId) {
    final track = link.queryParameters, type = (track['mime'] ?? '').contains('mp4') ? 'mp4' : 'webm';
    return File('${_folder.path}/$videoId.$type-${track['itag']}-${track['clen']}.part');
  }

  void dropParts(String videoId) {
    for (final file in _folder.listSync().whereType<File>()) {
      if (file.path.startsWith('${_folder.path}/$videoId.') && file.path.contains('.part')) file.deleteSync();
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
    try {
      final text = await _textOf(track);
      if (text.isNotEmpty) File('${_folder.path}/$videoId.vtt').writeAsStringSync(text);
    } on Exception catch (error) {
      const AppLog('Downloads').notice('Субтитры не сохранены: $error');
    }
  }
}
