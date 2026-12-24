import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/device.dart';
import '../core/saved_map.dart';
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

/// Звук на телефоне: очередь закачки и готовые файлы. Качает по одному ролику,
/// кусками с докачкой, поэтому обрыв сети начатого не теряет.
class SoundLibrary extends ChangeNotifier {
  SoundLibrary(this._folder, this._device, this._http, this._find, {this.pause = Future<void>.delayed}) {
    _folder.createSync(recursive: true);
    for (final note in _folder.listSync().whereType<File>().where((file) => file.path.endsWith('.json'))) {
      final sound = SavedSound.read(note);
      if (sound != null) _saved[sound.video.id] = sound;
    }
  }

  /// Продолжает закачки, прерванные закрытием приложения.
  void resume() {
    final fresh = switch (_plan['fresh']) {
      final List<Object?> ids => ids.toSet(),
      _ => const <Object?>{},
    };
    if (_plan['videos'] case final List<Object?> videos) {
      for (final map in videos.whereType<Map<String, Object?>>()) {
        download(Video.fromMap(map), isFresh: fresh.contains(map['id']));
      }
    }
    // Начатое, к которому уже не вернёмся.
    final wanted = {for (final video in waiting) video.id};
    for (final file in _folder.listSync().whereType<File>().where((file) => file.path.endsWith('.part'))) {
      if (!wanted.contains(file.uri.pathSegments.last.split('.').first)) file.deleteSync();
    }
  }

  /// Столько всегда оставляем телефону.
  static const reserve = 512 << 20;
  static const chunk = 1 << 20;
  static const _attempts = 4;

  /// После стольких неудач подряд новинки больше не просим: частые запросы кончаются запретом.
  static const _patience = 3;

  final Directory _folder;
  final Device _device;
  final http.Client _http;
  final FindSound _find;
  final Future<void> Function(Duration) pause;

  final _saved = <String, SavedSound>{};
  final _queue = Queue<Video>();
  final _problems = <String, String>{};

  /// Новинки из очереди: их выбрало приложение, а не человек.
  final _fresh = <String>{};
  Video? _current;
  double _progress = 0;
  bool _isRunning = false;

  /// Очередь на диске.
  late final _plan = SavedMap(File('${_folder.path}/queue.plan'));

  void _keepQueue() {
    _fresh.retainAll({for (final video in waiting) video.id});
    _plan['fresh'] = _fresh.toList();
    _plan['videos'] = [for (final video in waiting) video.toMap()];
  }

  /// Последние скачанные сверху.
  List<SavedSound> get saved => _saved.values.toList()..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  int get size => _saved.values.fold(0, (sum, sound) => sum + sound.size);
  SavedSound? operator [](String videoId) => _saved[videoId];
  List<Video> get waiting => [?_current, ..._queue];
  Map<String, String> get problems => Map.unmodifiable(_problems);

  /// Доля скачанного: 0…1, `null` — ролик не в очереди.
  double? progress(String videoId) {
    if (_saved.containsKey(videoId)) return 1;
    if (_current?.id == videoId) return _progress;
    return _queue.any((video) => video.id == videoId) ? 0 : null;
  }

  /// Просьба человека важнее новинок: она встаёт перед ними, а готовую новинку оставляет навсегда.
  void download(Video video, {bool isFresh = false}) {
    if (video.isLive || video.isUpcoming) return;
    if (progress(video.id) != null) return isFresh ? null : _keep(video.id);
    _problems.remove(video.id);
    if (isFresh) {
      _fresh.add(video.id);
      _queue.add(video);
    } else {
      final mine = _queue.where((other) => !_fresh.contains(other.id)).toList();
      final others = _queue.where((other) => _fresh.contains(other.id)).toList();
      _queue
        ..clear()
        ..addAll([...mine, video, ...others]);
    }
    _keepQueue();
    notifyListeners();
    if (!_isRunning) unawaited(_run());
  }

  void _keep(String videoId) {
    _fresh.remove(videoId);
    _keepQueue();
    if (_saved[videoId] case final sound? when sound.isFresh) _saved[videoId] = sound.kept();
    notifyListeners();
  }

  /// Новинки ждут следующего раза: сеть стала платной или YouTube начал отказывать.
  void _dropFresh() => _queue.removeWhere((video) => _fresh.contains(video.id));

  void cancel(String videoId) {
    _queue.removeWhere((video) => video.id == videoId);
    if (_current?.id == videoId) _current = null;
    _keepQueue();
    notifyListeners();
  }

  void remove(String videoId) {
    final sound = _saved.remove(videoId);
    if (sound == null) return;
    // Сначала запись: файл без неё готовым уже не считается.
    for (final file in [File('${_folder.path}/$videoId.json'), sound.file, ?sound.captions]) {
      if (file.existsSync()) file.deleteSync();
    }
    notifyListeners();
  }

  void clear() => _saved.keys.toList().forEach(remove);

  Future<void> _run() async {
    _isRunning = true;
    await _device.keepAlive(isNeeded: true);
    var refusals = 0;
    while (_queue.isNotEmpty) {
      final video = _current = _queue.removeFirst();
      _progress = 0;
      notifyListeners();
      try {
        final sound = await _save(video);
        if (sound != null) _saved[video.id] = sound;
        refusals = 0;
      } on _Metered {
        _dropFresh();
      } on Object catch (error) {
        _problems[video.id] = '$error';
        if (++refusals >= _patience) _dropFresh();
      }
      _current = null;
      _keepQueue();
      notifyListeners();
    }
    _isRunning = false;
    await _device.keepAlive(isNeeded: false);
  }

  /// `null` — закачку отменили.
  Future<SavedSound?> _save(Video video) async {
    var source = await _find(video.id), part = _part(source, video.id);
    var have = part.existsSync() ? part.lengthSync() : 0, failures = 0;
    int? total;
    while (total == null || have < total) {
      if (_current?.id != video.id) {
        _dropParts(video.id);
        return null;
      }
      if (_fresh.contains(video.id) && !await _device.isUnmetered()) throw const _Metered();
      final free = await _device.freeSpace(), need = reserve + ((total ?? have + chunk) - have);
      if (free < need) throw NoSpace(need - free);
      try {
        final (bytes, size) = await _piece(source, have);
        part.writeAsBytesSync(bytes, mode: FileMode.append, flush: true);
        have += bytes.length;
        total = size;
        failures = 0;
        _progress = have / size;
        notifyListeners();
      } on Exception catch (error) {
        if (++failures >= _attempts) rethrow;
        // Начатое больше самого файла: качаем заново.
        if (error is _Changed) part.deleteSync();
        await pause(Duration(seconds: 1 << failures));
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
    _dropParts(video.id);
    await _saveCaptions(source, video.id);
    final note = File('${_folder.path}/${video.id}.json');
    final about = {
      ...video.toMap(),
      'title': video.title.isEmpty ? source.info.title : video.title,
      'channel': video.channel.isEmpty ? source.info.channel : video.channel,
      'seconds': video.duration?.inSeconds ?? source.info.duration.inSeconds,
      'file': name,
      'size': total,
      'fresh': _fresh.contains(video.id),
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

  void _dropParts(String videoId) {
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

/// Новинки качаются только по безлимитной сети.
class _Metered implements Exception {
  const _Metered();
}

class _Changed implements Exception {
  const _Changed();
}
