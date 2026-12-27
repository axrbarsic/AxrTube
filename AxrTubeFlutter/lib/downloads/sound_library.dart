import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/calm.dart';
import '../core/device.dart';
import '../core/saved_map.dart';
import '../feed/video.dart';
import '../journal/journal.dart';
import '../youtube/errors.dart';
import '../youtube/player_info.dart';
import 'live_part.dart';
import 'pace.dart';
import 'saved_sound.dart';
import 'sound_download.dart';
import 'track_pull.dart';

export 'sound_download.dart' show FindSound, NoSpace, TextOf;

/// Звук и видео на телефоне: очередь закачки и готовые файлы. Звук качает по нескольку роликов сразу,
/// видео по одному, кусками с докачкой, поэтому обрыв сети начатого не теряет.
class SoundLibrary extends ChangeNotifier {
  SoundLibrary(
    this._folder,
    this._device,
    http.Client client,
    FindSound find, {
    Future<void> Function(Duration) pause = Future<void>.delayed,
    TextOf textOf = _noText,
    PullTrack? pull,
    Calm? calm,
  }) : _pause = pause,
       _calm = calm ?? Calm(),
       _loader = SoundDownload(_folder, _device, client, find, pause, textOf, pull ?? TrackPull.here(client)) {
    _folder.createSync(recursive: true);
    for (final note in _folder.listSync().whereType<File>().where((file) => file.path.endsWith('.json'))) {
      final sound = SavedSound.read(note);
      if (sound != null) _saved[sound.video.id] = sound;
    }
  }

  static Future<String> _noText(CaptionTrack _) async => '';

  /// Продолжает закачки, прерванные закрытием приложения.
  void resume() {
    Set<Object?> ids(String name) => switch (_plan[name]) {
      final List<Object?> ids => ids.toSet(),
      _ => const {},
    };
    final fresh = ids('fresh'), films = ids('films');
    if (_plan['videos'] case final List<Object?> videos) {
      for (final map in videos.whereType<Map<String, Object?>>()) {
        download(Video.fromMap(map), isFresh: fresh.contains(map['id']), withPicture: films.contains(map['id']));
      }
    }
    // Очередь вернулась сама, человек сейчас ничего не просил.
    _pace.started();
    // Начатое, к которому уже не вернёмся.
    final wanted = {for (final video in waiting) video.id};
    for (final file in _folder.listSync().whereType<File>().where((file) => file.path.contains('.part'))) {
      if (!wanted.contains(file.uri.pathSegments.last.split('.').first)) file.deleteSync();
    }
  }

  static const reserve = SoundDownload.reserve, chunk = SoundDownload.chunk;

  /// После стольких неудач подряд новинки больше не просим: частые запросы кончаются запретом.
  static const _patience = 3;

  /// Связь пропала: YouTube ни при чём, поэтому ждём недолго.
  static const _soon = Duration(seconds: 20);

  final Directory _folder;
  final Device _device;
  final SoundDownload _loader;
  final Future<void> Function(Duration) _pause;
  final Calm _calm;
  late final _pace = DownloadPace(memory: _plan);

  final _saved = <String, SavedSound>{};
  final _queue = Queue<Video>();
  final _problems = <String, String>{};

  /// Сколько раз подряд ролик не скачался, и нет ли сейчас связи вовсе.
  final _attempts = <String, int>{};
  bool _isOffline = false;

  /// Роликов, которые не даются уже третий раз.
  int get failing => _attempts.values.where((count) => count >= 3).length;

  /// Не скачалось: ждут следующей попытки.
  final _failed = <String, Video>{};
  Timer? _again;
  bool _isGone = false;

  /// Новинки из очереди: их выбрало приложение, а не человек.
  final _fresh = <String>{};

  /// С картинкой, а не только со звуком.
  final _films = <String>{};

  /// Качество картинки и сеть для неё задаются в настройках.
  int Function() filmSide = () => 1080;
  bool Function() filmsNeedWifi = () => false;

  /// Играющему ролику не хватает запаса: закачки уступают ему сеть.
  bool Function() mustYield = () => false;

  /// Соединений на все ролики вместе: четыре ролика по четыре или один с восемью.
  static const _connections = 16;
  int get _hands => _calm.isBusy ? 1 : (_connections ~/ max(1, _busy.length)).clamp(4, 8);

  /// Что качается сейчас.
  final _active = <String, _Loading>{};

  /// Отменённое ещё дописывает последний кусок: до этого заново за ролик не берёмся.
  final _busy = <String>{};
  bool _isRunning = false;
  int _refusals = 0;

  /// Срабатывает, когда освободилось место или появилась новая просьба.
  Completer<void>? _moved;

  /// Проценты и скорость. Сама библиотека сообщает только об изменениях в списке.
  late final ticks = DownloadTicks(_calm);
  bool isActive(String videoId) => _active.containsKey(videoId);

  /// Сколько роликов накачано частями.
  double get started => _active.values.fold(0, (sum, loading) => sum + loading.part);

  /// Байт в секунду на всех сразу.
  int get speed => _active.values.fold(0, (sum, loading) => sum + loading.speed);
  int get running => _active.length;
  bool get isMoving => _isRunning;

  /// До какого времени YouTube просил подождать.
  DateTime? get quietUntil => _pace.quietUntil;

  /// Очередь на диске.
  late final _plan = SavedMap(File('${_folder.path}/queue.plan'), calm: _calm);

  /// Новости самой закачки подождут, пока листают; на нажатие человека экран отвечает сразу.
  void _tell() => _calm.later(this, () {
    if (!_isGone) notifyListeners();
  });

  void _keepQueue() {
    final ids = {for (final video in waiting) video.id};
    _fresh.retainAll(ids);
    _films.retainAll(ids);
    _plan.addAll({
      'films': _films.toList(),
      'fresh': _fresh.toList(),
      'videos': [for (final video in waiting) video.toMap()],
    });
  }

  /// Последние скачанные сверху.
  List<SavedSound> get saved => _saved.values.toList()..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  int get count => _saved.length;
  int get size => _saved.values.fold(0, (sum, sound) => sum + sound.size);
  SavedSound? operator [](String videoId) => _saved[videoId];
  List<Video> get waiting => [for (final loading in _active.values) loading.video, ..._queue, ..._failed.values];
  Map<String, String> get problems => Map.unmodifiable(_problems);

  /// Скачан или стоит в очереди по просьбе человека, а не сам как новинка.
  bool isWanted(String videoId) =>
      _saved[videoId]?.isFresh == false ||
      progress(videoId) != null && !_saved.containsKey(videoId) && !_fresh.contains(videoId);

  /// Новинка, которую приложение взяло само.
  bool isNews(String videoId) => (_saved[videoId]?.isFresh ?? false) || _fresh.contains(videoId);

  /// Есть или качается картинка.
  bool hasFilm(String videoId) => _saved[videoId]?.film != null || _films.contains(videoId);

  /// Доля скачанного: 0…1, `null` — ролик не в очереди.
  double? progress(String videoId) {
    if (_saved.containsKey(videoId)) return 1;
    if (_active[videoId] case final loading?) return loading.part;
    return _failed.containsKey(videoId) || _queue.any((video) => video.id == videoId) ? 0 : null;
  }

  /// Просьба человека важнее новинок: она встаёт перед ними, а готовую новинку оставляет навсегда.
  void download(Video video, {bool isFresh = false, bool withPicture = false}) {
    if (video.isLive || video.isUpcoming) return;
    if (_failed.containsKey(video.id) && !isFresh) {
      _failed.remove(video.id);
    } else if (progress(video.id) != null) {
      return isFresh ? null : _keep(video.id);
    }
    _problems.remove(video.id);
    if (!isFresh) _pace.asked();
    withPicture ? _films.add(video.id) : _films.remove(video.id);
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
    _wake();
  }

  @override
  void dispose() {
    _isGone = true;
    _again?.cancel();
    ticks.dispose();
    super.dispose();
  }

  void _keep(String videoId) {
    _fresh.remove(videoId);
    _keepQueue();
    if (_saved[videoId] case final sound? when sound.isFresh) _saved[videoId] = sound.kept();
    notifyListeners();
  }

  /// Новинки ждут следующего раза: сеть стала платной или YouTube начал отказывать.
  void _dropFresh() {
    _queue.removeWhere((video) => _fresh.contains(video.id));
    _failed.removeWhere((id, _) => _fresh.contains(id));
  }

  /// Берётся за всё, что не скачалось: по кнопке и само через несколько минут.
  void retry({bool isAsked = false}) {
    _again?.cancel();
    if (isAsked) _pace.asked();
    final waiting = [..._failed.values];
    _failed.clear();
    _problems.clear();
    _queue.addAll(waiting);
    notifyListeners();
    if (_queue.isNotEmpty) _wake();
  }

  /// Приложение снова на экране: пока телефон спал, соединения умерли, и ждать ещё незачем.
  void wokeUp() {
    if (_isOffline) retry();
  }

  void cancel(String videoId) {
    _queue.removeWhere((video) => video.id == videoId);
    _active.remove(videoId);
    _failed.remove(videoId);
    _attempts.remove(videoId);
    if (_failed.isEmpty) _again?.cancel();
    _problems.remove(videoId);
    _keepQueue();
    notifyListeners();
  }

  void remove(String videoId) {
    final sound = _saved.remove(videoId);
    if (sound == null) return;
    // Сначала запись: файл без неё готовым уже не считается.
    for (final file in [File('${_folder.path}/$videoId.json'), sound.file, ?sound.film, ?sound.captions]) {
      if (file.existsSync()) file.deleteSync();
    }
    notifyListeners();
  }

  /// Играющий ролик остаётся: иначе звук оборвался бы на полуслове.
  void clear({bool onlyNews = false, String? except}) {
    for (final id in {..._saved.keys, for (final video in waiting) video.id}) {
      if (id == except || onlyNews && !isNews(id)) continue;
      cancel(id);
      remove(id);
    }
  }

  void _wake() {
    if (_isRunning) {
      if (_moved case final moved? when !moved.isCompleted) moved.complete();
    } else {
      unawaited(_run());
    }
  }

  Future<void> _run() async {
    _isRunning = true;
    await _device.keepAlive(isNeeded: true);
    while (!_isGone) {
      final moved = _moved = Completer();
      final isFree = await _device.isUnmetered();
      for (var video = _next(isFree: isFree); video != null; video = _next(isFree: isFree)) {
        unawaited(_load(video));
      }
      if (_busy.isEmpty) break;
      _tell();
      await moved.future;
    }
    _isRunning = false;
    if (_isGone) return;
    _tell();
    _again?.cancel();
    if (_failed.isNotEmpty || _queue.isNotEmpty) _again = Timer(_isOffline ? _soon : _pace.retryIn, retry);
    await _device.keepAlive(isNeeded: false);
  }

  /// Просьбы людей стоят в очереди раньше новинок. Видео тяжёлое, поэтому двух сразу не бывает.
  Video? _next({required bool isFree}) {
    final hasFilm = _active.keys.any(_films.contains);
    for (final video in _queue) {
      if (_busy.length >= _pace.limit(isFresh: _fresh.contains(video.id), isFree: isFree)) return null;
      if (_busy.contains(video.id) || hasFilm && _films.contains(video.id)) continue;
      _queue.remove(video);
      _pace.started();
      return video;
    }
    return null;
  }

  void _postpone(Video video, Object error) {
    _problems[video.id] = reasonOf(error);
    _failed[video.id] = video;
  }

  Future<void> _load(Video video) async {
    final id = video.id, loading = _active[id] = _Loading(video), isProbe = _pace.quiet != null;
    _busy.add(id);
    try {
      await _pause(_pace.turn(isFresh: _fresh.contains(id)));
      await _calm.rest();
      // Пока ждали своей очереди, YouTube отказал соседу: спрашивать следом нельзя.
      if (_pace.quiet != null && !isProbe) throw const Hushed();
      final sound = await _loader.save(
        DownloadOrder(
          video: video,
          pictureSide: _films.contains(id) ? filmSide() : null,
          isCancelled: () => _active[id] != loading,
          isFresh: () => _fresh.contains(id),
          mustYield: () => mustYield(),
          hands: () => _hands,
          rest: _calm.rest,
          isWifiOnly: () => _films.contains(id) && filmsNeedWifi(),
          onProgress: (part, speed) {
            loading.part = part;
            loading.speed = speed;
            ticks.tick();
          },
        ),
      );
      if (sound != null) {
        _saved[id] = sound;
        // Отменили, пока дописывался конец.
        if (_active[id] != loading) remove(id);
      }
      _attempts.remove(id);
      _isOffline = false;
      _refusals = 0;
      _pace.succeeded(isProbe: isProbe);
    } on Metered {
      _dropFresh();
    } on Hushed {
      if (_active[id] == loading) _queue.addFirst(video);
    } on WaitsForWifi catch (error) {
      if (_active[id] == loading) _postpone(video, error);
    } on Object catch (error) {
      _isOffline = isOffline(error);
      const log = AppLog('Downloads');
      // Обрыв связи — не поломка: закачка продолжится сама.
      _isOffline ? log.notice('$id: связь прервалась, $error') : log.error('$id: $error');
      if (_active[id] == loading) _postpone(video, error);
      if (!_isOffline) _attempts.update(id, (count) => count + 1, ifAbsent: () => 1);
      _pace.failed(error);
      // Подозрение в роботе проходит само: новинки дождутся конца паузы.
      if (error is! Suspected && ++_refusals >= _patience) _dropFresh();
    }
    if (_active[id] == loading) _active.remove(id);
    _busy.remove(id);
    if (_isGone) return;
    _keepQueue();
    _tell();
    _wake();
  }
}

class _Loading {
  _Loading(this.video);

  final Video video;
  double part = 0;
  int speed = 0;
}
