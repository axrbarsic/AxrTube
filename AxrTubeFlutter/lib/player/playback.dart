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
import 'receiver.dart';
import 'repairs.dart';
import 'sleep_timer.dart';
import 'source_finder.dart';
import 'sponsor_skipper.dart';
import 'track_choice.dart';
import 'traffic.dart';

export 'playback_view.dart';
export 'source_finder.dart' show Resolve;

/// Что играет, в каком виде и что дальше.
class Playback extends ChangeNotifier {
  Playback({
    required this.player,
    required this.settings,
    required Resolve resolve,
    required SavedSound? Function(String videoId) saved,
    required this._pageOf,
    required FindSponsors sponsorsOf,
    KeptStreams? streams,
    required SavedMap memory,
    Future<bool> Function() isMetered = PictureChoice.never,
    bool Function() isOnScreen = PictureChoice.always,
    Repairs? repairs,
  }) : _finder = SourceFinder(resolve, saved, streams),
       _repairs = repairs ?? Repairs(),
       _choice = PictureChoice(settings, isMetered: isMetered, isOnScreen: isOnScreen),
       sponsors = SponsorSkipper(settings, sponsorsOf),
       places = Places(memory),
       queue = PlayQueue(memory) {
    _watching = player.states.listen(_changed);
    _turns = player.turns.listen(
      (isNext) => unawaited(isNext ? next(why: TurnReason.outside) : previous(why: TurnReason.outside)),
    );
    settings.addListener(_settingsChanged);
  }

  final Player player;
  final Settings settings;
  final SourceFinder _finder;
  final Repairs _repairs;
  final Future<WatchPage> Function(String videoId) _pageOf;
  final SponsorSkipper sponsors;
  final Places places;
  final PlayQueue queue;
  final sleep = SleepTimer();
  late final StreamSubscription<PlayerState> _watching;
  late final StreamSubscription<bool> _turns;

  Video? current;
  PlayableSource? source;

  /// Похожие ролики, главы и канал; в боевом режиме спрашиваются, только когда понадобились.
  WatchPage? page;
  bool isOpening = false;

  /// Лента Shorts крутит ролик по кругу и без свёрнутого плеера.
  bool isShort = false;
  String? problem;

  /// YouTube не отдаёт этот ролик без входа.
  /// С заблокированной сети повторы только продлевают запрет.
  bool needsSignIn = false, isBlocked = false;

  /// Место и загрузка меняются дважды в секунду, экраны слушают их отдельно.
  final state = ValueNotifier(const PlayerState());

  /// Сколько байт потратил ролик и как быстро он качается.
  final traffic = Traffic();

  int _opening = 0;
  Timer? _repair;

  /// Человек хочет слышать ролик: на паузе обрыв чинить незачем.
  bool isWanted = true, _isFinished = false, _wasSoundOnly = false;
  Duration _kept = Duration.zero, _from = Duration.zero;

  final PictureChoice _choice;
  bool Function() mayGoOn = () => true;
  final _receiver = ReceiverSource();

  // MARK: Вид

  bool get isSoundOnly => _choice.isSoundOnly(current?.id);
  bool get hasPrevious => queue.hasPast;

  Future<void> toggle() async => isRepairing ? stopRepair() : await player.toggle();

  Future<void> retry() {
    _repairs.reset();
    return _reopen();
  }

  /// Ждём сеть или новый адрес, чтобы продолжить с той же секунды.
  bool get isRepairing => _repair?.isActive ?? false;

  void stopRepair() {
    _repair?.cancel();
    _opening++;
    isOpening = false;
    problem = 'Ролик прервался. Нажмите, чтобы продолжить.';
    notifyListeners();
  }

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
  Future<void> open(Video video, {List<Video>? from, String why = TurnReason.hand}) {
    _remember();
    if (from != null) {
      queue.replace(from, at: from.indexWhere((other) => other.id == video.id));
    } else {
      queue.place = null;
    }
    return _open(video, why: why);
  }

  Future<void> openShort(Video video) {
    queue.place = null;
    return _open(video, asShort: true);
  }

  /// Только слушать, даже если картинка разрешена.
  Future<void> listen(Video video) => _openAs(video, withPicture: false);

  /// С картинкой, даже если включена экономия трафика.
  Future<void> watch(Video video) => _openAs(video, withPicture: true);

  Future<void> _openAs(Video video, {required bool withPicture}) {
    _choice.choose(video.id, withPicture: withPicture);
    return current?.id == video.id ? _reopen() : open(video);
  }

  Future<void> playQueue(int place, {String why = TurnReason.hand}) async {
    final video = queue.videos.elementAtOrNull(place);
    if (video == null) return;
    _remember();
    queue.place = place;
    await _open(video, why: why);
  }

  void _remember() {
    if (current case final last? when !isShort) queue.remember(last);
  }

  Future<void> _open(Video video, {bool asShort = false, bool isAgain = false, Duration? from, String? why}) async {
    final opening = ++_opening;
    _repair?.cancel();
    isWanted = true;
    _keepPlace();
    final isNew = current?.id != video.id;
    current = video;
    source = null;
    problem = null;
    needsSignIn = isBlocked = false;
    isOpening = true;
    isShort = asShort;
    _isFinished = false;
    if (isNew) {
      page = null;
      traffic.restart();
      _repairs.reset();
    }
    queue.keep(current!, isShort: isShort);
    notifyListeners();
    if (isNew || !isAgain) unawaited(sponsors.show(asShort ? null : video));
    await _choice.settle();
    if (opening != _opening) return;
    _wasSoundOnly = isSoundOnly;
    if (!settings.combatMode && !asShort) unawaited(_loadPage(video.id));
    try {
      final found = await _finder.find(
        video,
        isSoundOnly: isSoundOnly,
        lightest: settings.combatMode,
        excluded: from == null ? null : _repairs.excluded,
        forReceiver: state.value.receiver != null,
      );
      if (opening != _opening) return;
      source = found;
      TurnReason.note(
        video.id,
        found.kind,
        isAgain ? TurnReason.again : why ?? TurnReason.hand,
        isSoundOnly: isSoundOnly,
      );
      if (video.title.isEmpty) current = video.named(found.info.title, found.info.channel);
      queue.keep(current!, isShort: isShort);
      _kept = _from = from ?? (asShort ? Duration.zero : places[video.id]);
      unawaited(player.applyChoice(settings));
      await player.open(found, start: _kept, hasCover: !settings.combatMode);
      if (speed != 1) await player.setSpeed(speed);
    } on Exception catch (error) {
      if (opening != _opening || from != null && _repairAfter(_repairs.refused(error), from)) return;
      problem = reasonOf(error);
      const AppLog('Player').error('${video.id}: $error');
      needsSignIn = error is SignInRequired;
      isBlocked = error is Suspected;
    }
    if (opening != _opening) return;
    isOpening = false;
    notifyListeners();
  }

  /// `false` — попытки кончились, причину покажет экран.
  bool _repairAfter(Duration? wait, Duration from) {
    final video = current;
    if (wait == null || video == null) return false;
    _opening++;
    isOpening = true;
    _repair = Timer(wait, () => unawaited(_open(video, asShort: isShort, isAgain: true, from: from)));
    notifyListeners();
    return true;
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

  // MARK: Следующий и предыдущий

  /// Сначала очередь, а когда она закончилась — рекомендации.
  Future<void> next({bool isEnd = false, String why = TurnReason.hand}) async {
    final last = current;
    if (last == null) return;
    if (queue.next case final video?) {
      _remember();
      queue.place = queue.place! + 1;
      return _open(video, why: why);
    }
    if (queue.place != null) queue.clear();
    if (isEnd && !settings.autoplay) return notifyListeners();
    await _loadPage(last.id);
    if (current?.id != last.id || isEnd && !_isFinished) return;
    if (queue.advice(page?.related ?? const [], after: last) case final video?) await open(video, why: why);
  }

  Future<void> previous({String why = TurnReason.hand}) async {
    if (queue.goBack() case final video?) return _open(video, why: why);
    await player.seek(Duration.zero);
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

  Future<void> close() async {
    _opening++;
    _repair?.cancel();
    _keepPlace();
    current = null;
    source = null;
    page = null;
    problem = null;
    isOpening = false;
    isShort = false;
    queue.place = null;
    queue.keep(null);
    sleep.set(null, () {});
    unawaited(sponsors.show(null));
    notifyListeners();
    await player.stop();
  }

  // MARK: Что сообщает служба

  /// Экран открыли заново, а служба всё это время играла.
  void _adopt(PlayerState now) {
    if (now.videoId == null || now.isEnded) return;
    final last = queue.restore(now.videoId!);
    if (last == null) return;
    current = last;
    _wasSoundOnly = now.picture == null;
    unawaited(sponsors.show(last));
    if (!settings.combatMode) unawaited(_loadPage(last.id));
    notifyListeners();
  }

  void _changed(PlayerState now) {
    state.value = now;
    traffic.record(now.traffic, DateTime.now(), isCurrent: now.videoId == current?.id);
    if (current == null && !isOpening) _adopt(now);
    // Пока ищем новый ролик, служба ещё рассказывает о прошлом.
    if (current == null || isOpening || now.videoId != current!.id) return;
    if (_receiver.isNeeded(now.receiver, source, withPicture: !isSoundOnly)) return unawaited(_reopen());
    if (now.error case final error? when problem == null) {
      isWanted = now.wants ?? isWanted;
      final mayRepair = isWanted && source?.url.scheme != 'file';
      if (mayRepair && _repairAfter(_repairs.failed(source, now.position - _from), now.position)) {
        return const AppLog('Player').notice('[source] ${current!.id}: $error, ищу другой адрес');
      }
      problem = 'Не играет: $error';
      const AppLog('Player').error('${current!.id}: $error');
      return notifyListeners();
    }
    if (now.isEnded) return _ended();
    _isFinished = false;
    isWanted = now.wants ?? (now.isPlaying || now.isLoading && isWanted);
    if (!now.isPlaying) return _keepPlace();
    if (!isShort) unawaited(_watchNetwork());
    // Место пишется и при показе на телевизоре: приложение могут закрыть в любую секунду.
    if ((now.position - _kept).abs() >= const Duration(seconds: 10)) _keepPlace();
    // На телевизоре вставки пропускает он сам.
    if (now.receiver?.isApp ?? false) return;
    if (sponsors.check(now.position) case final end?) unawaited(leap(end));
  }

  /// Wi-Fi сменился мобильной сетью посреди ролика или наоборот.
  Future<void> _watchNetwork() async {
    final opening = _opening, hasChanged = await _choice.hasChanged(DateTime.now());
    if (hasChanged && opening == _opening && isSoundOnly != _wasSoundOnly) await _reopen();
  }

  void _ended() {
    if (isShort) return unawaited(player.toggle());
    if (_isFinished) return;
    _isFinished = true;
    places.finish(current!.id);
    if (mayGoOn()) unawaited(next(isEnd: true, why: TurnReason.ended));
  }

  // MARK: Место остановки

  void _keepPlace() {
    final video = current, now = state.value;
    if (video == null || isOpening || isShort || now.videoId != video.id || now.isEnded) return;
    if (now.position < const Duration(seconds: 5) || source?.info.isLive == true) return;
    _kept = now.position;
    if (!Watched.isEnd(now.position, length)) return places.keep(video.id, now.position);
    if (!isFinished(video.id)) places.finish(video.id);
  }

  @override
  void dispose() {
    _repair?.cancel();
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
