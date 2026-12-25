import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/saved_map.dart';
import '../downloads/saved_sound.dart';
import '../feed/video.dart';
import '../feed/watched.dart';
import '../settings/settings.dart';
import '../watch/watch_page.dart';
import '../youtube/errors.dart';
import '../youtube/source_resolver.dart';
import '../journal/journal.dart';
import 'kept_streams.dart';
import 'picture_choice.dart';
import 'places.dart';
import 'play_queue.dart';
import 'playback_view.dart';
import 'player.dart';
import 'sleep_timer.dart';
import 'sponsor_skipper.dart';
import 'track_choice.dart';
import 'traffic.dart';

export 'playback_view.dart';

typedef Resolve = Future<PlayableSource> Function(String videoId, {bool audioOnly, bool lightest});

/// Что играет, в каком виде и что дальше.
class Playback extends ChangeNotifier {
  Playback({
    required this.player,
    required this.settings,
    required this._resolve,
    required this._saved,
    required this._pageOf,
    required FindSponsors sponsorsOf,
    this._streams,
    required this._memory,
    this._isMetered = _never,
  }) : sponsors = SponsorSkipper(settings, sponsorsOf),
       places = Places(_memory),
       queue = PlayQueue(_memory) {
    _watching = player.states.listen(_changed);
    _turns = player.turns.listen((isNext) => unawaited(isNext ? next() : previous()));
    settings.addListener(_settingsChanged);
  }

  static Future<bool> _never() async => false;

  final Player player;
  final Settings settings;
  final Resolve _resolve;
  final SavedSound? Function(String videoId) _saved;
  final Future<WatchPage> Function(String videoId) _pageOf;
  final Future<bool> Function() _isMetered;
  final SavedMap _memory;
  final KeptStreams? _streams;
  final SponsorSkipper sponsors;
  final Places places;
  final PlayQueue queue;
  final sleep = SleepTimer();
  late final StreamSubscription<PlayerState> _watching;
  late final StreamSubscription<bool> _turns;

  /// Ролик дослушан до конца.
  void Function(String videoId)? onFinished;

  Video? current;
  PlayableSource? source;

  /// Похожие ролики, главы и канал; в боевом режиме спрашиваются, только когда понадобились.
  WatchPage? page;
  bool isOpening = false;

  /// Лента Shorts крутит ролик по кругу и без свёрнутого плеера.
  bool isShort = false;
  String? problem;

  /// YouTube не отдаёт этот ролик без входа.
  bool needsSignIn = false;

  /// Просмотренное за этот запуск, от старого к новому, и место в очереди.
  final _history = <(Video, int?)>[];

  /// Место и загрузка меняются дважды в секунду, экраны слушают их отдельно.
  final state = ValueNotifier(const PlayerState());

  /// Сколько байт потратил ролик и как быстро он качается.
  final traffic = Traffic();

  static const _quick = Duration(seconds: 4);
  int _opening = 0;
  bool _isFinished = false, _wasSoundOnly = false;
  Duration _kept = Duration.zero;

  late final _choice = PictureChoice(settings);

  // MARK: Вид

  bool get isSoundOnly => _choice.isSoundOnly(current?.id);
  bool get withPicture => !isSoundOnly;
  bool get hasNext =>
      queue.next != null || (page?.related.isNotEmpty ?? false) || current != null && settings.combatMode;
  bool get hasPrevious => _history.isNotEmpty;
  double get speed => settings.speed;

  Future<void> toggle() => player.toggle();

  Future<void> retry() => _reopen();

  Future<void> setPicture({required bool isOn}) async {
    final id = current?.id;
    if (id == null || settings.combatMode) return;
    _choice.choose(id, withPicture: isOn);
    await _reopen();
  }

  void _settingsChanged() {
    if (current == null) return;
    unawaited(player.setSpeed(settings.speed));
    unawaited(player.applyChoice(settings));
    if (isSoundOnly != _wasSoundOnly && !isShort) unawaited(_reopen());
    notifyListeners();
  }

  Future<void> _reopen() async {
    if (current case final video?) await _open(video, isAgain: true);
  }

  // MARK: Открытие

  /// С [from] ролики играют подряд; без него дальше идут рекомендации.
  Future<void> open(Video video, {List<Video>? from}) {
    _remember();
    if (from != null) {
      queue.replace(from, at: from.indexWhere((other) => other.id == video.id));
    } else {
      queue.place = null;
    }
    return _open(video);
  }

  Future<void> openShort(Video video) {
    queue.place = null;
    return _open(video, asShort: true);
  }

  /// Только слушать, даже если картинка разрешена.
  Future<void> listen(Video video) {
    _choice.choose(video.id, withPicture: false);
    return current?.id == video.id ? _reopen() : open(video);
  }

  /// С картинкой, даже если включена экономия трафика.
  Future<void> watch(Video video) {
    _choice.choose(video.id, withPicture: true);
    return current?.id == video.id ? _reopen() : open(video);
  }

  Future<void> playQueue(int place) async {
    final video = queue.videos.elementAtOrNull(place);
    if (video == null) return;
    _remember();
    queue.place = place;
    await _open(video);
  }

  void _remember() {
    if (current case final last? when !isShort) _history.add((last, queue.place));
  }

  Future<void> _open(Video video, {bool asShort = false, bool isAgain = false}) async {
    final opening = ++_opening;
    _keepPlace();
    final isNew = current?.id != video.id;
    current = video;
    source = null;
    problem = null;
    needsSignIn = false;
    isOpening = true;
    isShort = asShort;
    _isFinished = false;
    if (isNew) {
      page = null;
      traffic.restart();
    }
    _keepCurrent();
    notifyListeners();
    if (isNew || !isAgain) unawaited(sponsors.show(asShort ? null : video));
    if (settings.dataSaver == DataSaver.cellular) _choice.isCostly = await _isMetered();
    if (opening != _opening) return;
    _wasSoundOnly = isSoundOnly;
    if (!settings.combatMode && !asShort) unawaited(_loadPage(video.id));
    try {
      final found = await _find(video);
      if (opening != _opening) return;
      source = found;
      const AppLog('Player').notice('[open] ${video.id}: ${isSoundOnly ? 'нужен звук' : 'нужно видео'}, ${found.kind}');
      if (video.title.isEmpty) current = video.named(found.info.title, found.info.channel);
      _keepCurrent();
      _kept = asShort ? Duration.zero : places[video.id];
      unawaited(player.applyChoice(settings));
      await player.open(found, start: _kept);
      if (speed != 1) await player.setSpeed(speed);
    } on Exception catch (error) {
      if (opening != _opening) return;
      problem = reasonOf(error);
      const AppLog('Player').error('${video.id}: $error');
      needsSignIn = error is SignInRequired;
    }
    if (opening != _opening) return;
    isOpening = false;
    notifyListeners();
  }

  /// Скачанный звук играет без сети, а при обрыве заменяет и видео. Недавно смотренное есть в кэше.
  Future<PlayableSource> _find(Video video) async {
    final saved = _saved(video.id), sound = saved?.filmSource ?? saved?.source;
    if (saved != null && isSoundOnly) return saved.source;
    if (saved?.filmSource case final film?) return film;
    try {
      final asked = _resolve(video.id, audioOnly: isSoundOnly, lightest: settings.combatMode)..ignore();
      // Ролик лежит на телефоне целиком: если YouTube не ответил быстро, играем с диска.
      final whole = await _streams?.whole(video.id, audioOnly: isSoundOnly);
      final found = whole == null ? await asked : await asked.timeout(_quick, onTimeout: () => whole);
      _streams?.note(found, audioOnly: isSoundOnly);
      return found;
    } on Exception catch (error) {
      const AppLog('Player').error('${video.id}: источник не дали: $error');
      final kept = sound ?? await _streams?.restore(video.id, audioOnly: isSoundOnly);
      if (kept != null) return kept;
      rethrow;
    }
  }

  Future<void> _loadPage(String id) async {
    if (page != null) return;
    try {
      final found = await _pageOf(id);
      if (current?.id != id) return;
      page = found;
      notifyListeners();
    } on Exception catch (error) {
      const AppLog('Player').notice('Похожих роликов нет: $error');
    }
  }

  void _keepCurrent() =>
      _memory['playing'] = {'video': current!.toMap(), 'place': queue.place, if (isShort) 'short': true};

  // MARK: Следующий и предыдущий

  /// Сначала очередь, а когда она закончилась — рекомендации.
  Future<void> next({bool isEnd = false}) async {
    final last = current;
    if (last == null) return;
    if (queue.next case final video?) {
      _remember();
      queue.place = queue.place! + 1;
      return _open(video);
    }
    if (queue.place != null) queue.clear();
    if (isEnd && !settings.autoplay) return notifyListeners();
    await _loadPage(last.id);
    if (current?.id != last.id || isEnd && !_isFinished) return;
    // YouTube часто советует ролик, с которого только что ушли: без проверки два ролика играли бы по кругу.
    final related = page?.related ?? const <Video>[], seen = {last.id, for (final (video, _) in _history) video.id};
    final fresh = related.where((video) => !seen.contains(video.id)).firstOrNull ?? related.firstOrNull;
    if (fresh != null) await open(fresh);
  }

  Future<void> previous() async {
    if (_history.isEmpty) return player.seek(Duration.zero);
    final (video, place) = _history.removeLast();
    queue.place = place != null && queue.videos.elementAtOrNull(place)?.id == video.id ? place : null;
    await _open(video);
  }

  /// Ставит ролик в конец очереди.
  bool enqueue(Video video) {
    final isIn = queue.add(video);
    notifyListeners();
    return isIn;
  }

  void editQueue(void Function(PlayQueue queue) change) {
    change(queue);
    notifyListeners();
  }

  Future<void> skipOffer() async {
    if (sponsors.accept() case final end?) await _leap(end);
  }

  Future<void> _leap(Duration to) => SponsorSkipper.reachesEnd(to, length) ? player.seek(length) : player.seek(to);

  Future<void> close() async {
    _opening++;
    _keepPlace();
    current = null;
    source = null;
    page = null;
    problem = null;
    isOpening = false;
    isShort = false;
    queue.place = null;
    _memory['playing'] = null;
    unawaited(sponsors.show(null));
    notifyListeners();
    await player.stop();
  }

  // MARK: Что сообщает служба

  /// Экран открыли заново, а служба всё это время играла.
  void _adopt(PlayerState now) {
    final last = _memory['playing'];
    if (now.videoId == null || now.isEnded || last is! Map<String, Object?> || last['short'] == true) return;
    if (last['video'] case final Map<String, Object?> video when video['id'] == now.videoId) {
      current = Video.fromMap(video);
      queue.place = last['place'] as int?;
      _wasSoundOnly = now.picture == null;
      unawaited(sponsors.show(current));
      if (!settings.combatMode) unawaited(_loadPage(current!.id));
      notifyListeners();
    }
  }

  void _changed(PlayerState now) {
    state.value = now;
    traffic.record(now.traffic, DateTime.now(), isCurrent: now.videoId == current?.id);
    if (current == null && !isOpening) _adopt(now);
    // Пока ищем новый ролик, служба ещё рассказывает о прошлом.
    if (current == null || isOpening || now.videoId != current!.id) return;
    if (now.error case final error? when problem == null) {
      problem = 'Не играет: $error';
      const AppLog('Player').error('${current!.id}: $error');
      return notifyListeners();
    }
    if (now.isEnded) return _ended();
    _isFinished = false;
    if (!now.isPlaying) return _keepPlace();
    if (sponsors.check(now.position) case final end?) {
      unawaited(_leap(end));
      return;
    }
    if ((now.position - _kept).abs() >= const Duration(seconds: 10)) _keepPlace();
  }

  void _ended() {
    if (isShort) {
      unawaited(player.toggle());
      return;
    }
    if (_isFinished) return;
    _isFinished = true;
    _finish(current!.id);
    unawaited(next(isEnd: true));
  }

  // MARK: Место остановки

  Duration place(String videoId) => places[videoId];
  bool isFinished(String videoId) => places.isFinished(videoId);
  Watched? watched(Video video) => places.watched(video);

  void _keepPlace() {
    final video = current, now = state.value;
    if (video == null || isOpening || isShort || now.videoId != video.id || now.isEnded) return;
    if (now.position < const Duration(seconds: 5) || source?.info.isLive == true) return;
    _kept = now.position;
    if (!Watched.isEnd(now.position, length)) return places.keep(video.id, now.position);
    if (!isFinished(video.id)) _finish(video.id);
  }

  void _finish(String videoId) {
    places.finish(videoId);
    onFinished?.call(videoId);
  }

  @override
  void dispose() {
    _keepPlace();
    settings.removeListener(_settingsChanged);
    unawaited(_watching.cancel());
    unawaited(_turns.cancel());
    sponsors.dispose();
    sleep.dispose();
    state.dispose();
    super.dispose();
  }
}
