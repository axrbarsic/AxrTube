import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/calm.dart';
import '../core/device.dart';
import '../feed/video.dart';
import '../journal/journal.dart';
import '../youtube/errors.dart';
import '../youtube/player_info.dart';
import 'download_plan.dart';
import 'helpers.dart';
import 'live_part.dart';
import 'pace.dart';
import 'saved_sound.dart';
import 'silence.dart';
import 'sound_download.dart';
import 'sound_shelf.dart';
import 'track_pull.dart';

export 'clear_library.dart';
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
       _loader = SoundDownload(_folder, _device, client, find, pause, textOf, pull ?? TrackPull.here(client));

  static Future<String> _noText(CaptionTrack _) async => '';

  /// Продолжает закачки, прерванные закрытием приложения.
  void resume() {
    for (final (:video, :isFresh, :withPicture) in _plan.read()) {
      download(video, isFresh: isFresh, withPicture: withPicture);
    }
    // Очередь вернулась сама, человек сейчас ничего не просил.
    _pace.started();
    _saved.dropParts(except: {for (final video in waiting) video.id});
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
  late final _pace = DownloadPace(memory: _plan.memory);

  late final _saved = SoundShelf(_folder);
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

  /// Сколько готовых роликов брать у соседа сразу.
  static const _lent = 2;
  int get _hands => _calm.isBusy ? 1 : (_connections ~/ max(1, _busy.length)).clamp(4, 8);

  /// Что качается сейчас.
  final _active = <String, Loading>{};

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
  Silence get silence => _pace.mine;

  /// Соседние телефоны: часть работы делают они.
  Helpers get helpers => _pace.helpers;
  set helpers(Helpers helpers) => _pace.helpers = helpers;

  /// Что собираемся качать. Не давшееся сюда не входит: пусть его попробует сосед.
  List<String> get wanted => [..._active.keys, for (final video in _queue) video.id];

  /// У соседа новости: что-то готово, начался или кончился запрет.
  void heardNeighbour() {
    final ready = [..._failed.values.where(_isLent)];
    for (final video in ready) {
      _failed.remove(video.id);
      _queue.add(video);
    }
    if (_queue.any((video) => _isLent(video) || _pace.quiet == null && !_isTheirs(video))) _wake();
    _tell();
  }

  bool _isLent(Video video) => helpers.has(video.id, withFilm: _films.contains(video.id));

  /// Свою просьбу человек ждать не должен, поэтому делятся только новинки.
  bool _isTheirs(Video video) => _fresh.contains(video.id) && helpers.takes(video.id);

  /// Очередь на диске.
  late final _plan = DownloadPlan(_folder, _calm);

  /// Новости самой закачки подождут, пока листают; на нажатие человека экран отвечает сразу.
  void _tell() => _calm.later(this, () {
    if (!_isGone) notifyListeners();
  });

  void _keepQueue() {
    final ids = {for (final video in waiting) video.id};
    _fresh.retainAll(ids);
    _films.retainAll(ids);
    _plan.keep(waiting, fresh: _fresh, films: _films);
  }

  List<SavedSound> get saved => _saved.all;
  int get count => _saved.ids.length;
  int get size => _saved.size;
  SavedSound? operator [](String videoId) => _saved[videoId];
  List<Video> get waiting => [for (final loading in _active.values) loading.video, ..._queue, ..._failed.values];
  Map<String, String> get problems => Map.unmodifiable(_problems);

  /// Скачан или стоит в очереди по просьбе человека, а не сам как новинка.
  bool isWanted(String videoId) =>
      _saved[videoId]?.isFresh == false ||
      progress(videoId) != null && _saved[videoId] == null && !_fresh.contains(videoId);

  /// Новинка, которую приложение взяло само.
  bool isNews(String videoId) => (_saved[videoId]?.isFresh ?? false) || _fresh.contains(videoId);

  /// Есть или качается картинка.
  bool hasFilm(String videoId) => _saved[videoId]?.film != null || _films.contains(videoId);

  /// Доля скачанного: 0…1, `null` — ролик не в очереди.
  double? progress(String videoId) {
    if (_saved[videoId] != null) return 1;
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
    if (_saved.remove(videoId)) notifyListeners();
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
      final id = video.id, isLent = _isLent(video);
      if (_busy.contains(id) || !isLent && _isTheirs(video)) continue;
      // Готовое у соседа берём и во время запрета: YouTube об этом не узнает.
      final limit = isLent ? _lent : _pace.limit(isFresh: _fresh.contains(id), isFree: isFree);
      if (_busy.length >= limit || !isLent && hasFilm && _films.contains(id)) continue;
      _queue.remove(video);
      if (!isLent) _pace.started();
      return video;
    }
    return null;
  }

  void _postpone(Video video, Object error) {
    _problems[video.id] = reasonOf(error);
    _failed[video.id] = video;
  }

  DownloadOrder _order(Loading loading) {
    final video = loading.video, id = video.id;
    return DownloadOrder(
      video: video,
      pictureSide: _films.contains(id) ? filmSide() : null,
      isCancelled: () => _active[id] != loading,
      isFresh: () => _fresh.contains(id),
      mustYield: () => !_isGone && mustYield(),
      hands: () => _hands,
      rest: _calm.rest,
      isWifiOnly: () => _films.contains(id) && filmsNeedWifi(),
      onProgress: (part, speed) {
        loading.part = part;
        loading.speed = speed;
        ticks.tick();
      },
    );
  }

  Future<void> _load(Video video) async {
    final id = video.id, loading = _active[id] = Loading(video), isLent = _isLent(video);
    final isProbe = !isLent && _pace.quiet != null;
    _busy.add(id);
    try {
      final order = _order(loading);
      final SavedSound? sound;
      if (isLent) {
        sound = await helpers.borrow(order);
        // Не вышло: ролик встаёт в общую очередь, и в тишину YouTube о нём не спросят.
        if (sound == null) throw const Hushed();
      } else {
        await _pause(_pace.turn(isFresh: _fresh.contains(id)));
        await _calm.rest();
        // Пока ждали своей очереди, YouTube отказал соседу: спрашивать следом нельзя.
        if (_pace.quiet != null && !isProbe) throw const Hushed();
        sound = await _loader.save(order);
      }
      if (sound != null) {
        _saved[id] = sound;
        // Отменили, пока дописывался конец.
        if (_active[id] != loading) remove(id);
      }
      _attempts.remove(id);
      _isOffline = false;
      if (!isLent) {
        _refusals = 0;
        _pace.succeeded(isProbe: isProbe);
      }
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
