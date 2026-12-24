import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/saved_map.dart';
import '../downloads/saved_sound.dart';
import '../feed/video.dart';
import '../youtube/client_profile.dart';
import '../youtube/player_info.dart';
import '../youtube/source_resolver.dart';
import 'player.dart';
import 'sponsors.dart';

typedef Resolve = Future<PlayableSource> Function(String videoId, {bool audioOnly, bool lightest});

/// Что играет и что дальше: очередь, место остановки, пропуск вставок.
class Playback extends ChangeNotifier {
  Playback({
    required this.player,
    required this._resolve,
    required this._saved,
    required this._sponsorsOf,
    required this._memory,
  }) {
    _watching = player.states.listen(_changed);
    _turns = player.turns.listen((isNext) => unawaited(isNext ? next() : previous()));
  }

  /// Ближе к концу ролик считается дослушанным и в следующий раз начнётся сначала.
  static const _tail = Duration(seconds: 15);
  static const _remembered = 300;

  final Player player;
  final Resolve _resolve;
  final SavedSound? Function(String videoId) _saved;
  final Future<List<Sponsor>> Function(String videoId) _sponsorsOf;
  final SavedMap _memory;
  late final StreamSubscription<PlayerState> _watching;
  late final StreamSubscription<bool> _turns;

  Video? current;
  PlayableSource? source;
  bool isOpening = false;
  String? problem;
  List<Video> queue = const [];

  /// Место и загрузка меняются дважды в секунду, экраны слушают их отдельно.
  final state = ValueNotifier(const PlayerState());

  List<Sponsor> _sponsors = const [];
  int _opening = 0;
  bool _isFinished = false;
  Duration _kept = Duration.zero;
  double speed = 1;

  bool get withPicture => _memory['picture'] == true;
  bool get isLight => _memory['light'] == true;
  int get _index => queue.indexWhere((video) => video.id == current?.id);
  bool get hasNext => _index >= 0 && _index + 1 < queue.length;
  bool get hasPrevious => _index > 0;

  Duration get length => state.value.duration ?? source?.info.duration ?? current?.duration ?? Duration.zero;

  Future<void> open(Video video, {List<Video>? from}) async {
    final opening = ++_opening;
    _keepPlace();
    queue = from ?? (queue.any((other) => other.id == video.id) ? queue : [video]);
    current = video;
    source = null;
    problem = null;
    isOpening = true;
    _keepQueue();
    _sponsors = const [];
    _isFinished = false;
    notifyListeners();
    unawaited(_loadSponsors(video.id, opening));
    try {
      final found = _local(video) ?? await _resolve(video.id, audioOnly: !withPicture, lightest: isLight);
      if (opening != _opening) return;
      source = found;
      if (video.title.isEmpty) _name(video, found.info);
      _kept = place(video.id);
      await player.open(found, start: _kept);
    } on Exception catch (error) {
      if (opening != _opening) return;
      problem = '$error';
    }
    if (opening != _opening) return;
    isOpening = false;
    notifyListeners();
  }

  void _name(Video video, PlayerInfo info) {
    final named = video.named(info.title, info.channel);
    current = named;
    queue = [for (final other in queue) other.id == video.id ? named : other];
    _keepQueue();
  }

  void _keepQueue() => _memory['playing'] = {
    'id': current!.id,
    'queue': [for (final item in queue) item.toMap()],
  };

  /// Скачанный звук играет без сети. С картинкой он не подходит.
  PlayableSource? _local(Video video) {
    final sound = withPicture ? null : _saved(video.id);
    if (sound == null) return null;
    return PlayableSource(
      info: PlayerInfo(
        videoId: video.id,
        title: sound.video.title,
        channel: sound.video.channel,
        duration: sound.video.duration ?? Duration.zero,
        isLive: false,
        hls: null,
        formats: const [],
      ),
      url: sound.file.uri,
      agent: ClientProfile.web.agent,
      isHls: false,
    );
  }

  Future<void> _loadSponsors(String videoId, int opening) async {
    final found = await _sponsorsOf(videoId);
    if (opening == _opening) _sponsors = found;
  }

  Future<void> next() async {
    if (hasNext) await open(queue[_index + 1]);
  }

  /// Как в других плеерах: сначала к началу ролика, а в самом начале — к прошлому.
  Future<void> previous() async {
    if (hasPrevious && state.value.position < const Duration(seconds: 5)) {
      await open(queue[_index - 1]);
    } else {
      await player.seek(Duration.zero);
    }
  }

  Future<void> skip(Duration step) {
    final to = state.value.position + step, end = length;
    return player.seek(to < Duration.zero ? Duration.zero : (end > Duration.zero && to > end ? end : to));
  }

  Future<void> setSpeed(double value) async {
    speed = value;
    notifyListeners();
    await player.setSpeed(value);
  }

  Future<void> setPicture({required bool isOn}) async {
    _memory['picture'] = isOn;
    await _reopen();
  }

  /// Самый лёгкий звук для плохой сети.
  Future<void> setLight({required bool isOn}) async {
    _memory['light'] = isOn;
    await _reopen();
  }

  Future<void> _reopen() async {
    notifyListeners();
    if (current case final video?) await open(video);
  }

  Future<void> close() async {
    _opening++;
    _keepPlace();
    current = null;
    source = null;
    problem = null;
    isOpening = false;
    queue = const [];
    _memory['playing'] = null;
    notifyListeners();
    await player.stop();
  }

  /// Экран открыли заново, а служба всё это время играла.
  void _adopt(PlayerState now) {
    final last = _memory['playing'];
    if (now.videoId == null || now.isEnded || last is! Map<String, Object?> || last['id'] != now.videoId) return;
    final saved = last['queue'];
    if (saved is! List<Object?>) return;
    queue = [...saved.whereType<Map<String, Object?>>().map(Video.fromMap)];
    current = queue.where((video) => video.id == now.videoId).firstOrNull;
    if (current == null) return;
    unawaited(_loadSponsors(current!.id, _opening));
    notifyListeners();
  }

  void _changed(PlayerState now) {
    state.value = now;
    if (current == null && !isOpening) _adopt(now);
    // Пока ищем новый ролик, служба ещё рассказывает о прошлом.
    if (current == null || isOpening || now.videoId != current!.id) return;
    if (now.error case final error? when problem == null) {
      problem = 'Не играет: $error';
      notifyListeners();
      return;
    }
    if (now.isEnded) {
      if (_isFinished) return;
      _isFinished = true;
      _finish(current!.id);
      unawaited(next());
      return;
    }
    _isFinished = false;
    if (!now.isPlaying) {
      _keepPlace();
      return;
    }
    for (final part in _sponsors) {
      if (now.position >= part.start && now.position < part.end - const Duration(milliseconds: 500)) {
        // Вернуться во вставку вручную можно: второй раз она не пропускается.
        _sponsors = [..._sponsors.where((other) => other != part)];
        unawaited(player.seek(part.end));
        return;
      }
    }
    if ((now.position - _kept).abs() >= const Duration(seconds: 10)) _keepPlace();
  }

  // MARK: Место остановки

  Map<String, Object?> get _places => switch (_memory['places']) {
    final Map<String, Object?> map => map,
    _ => {},
  };

  Duration place(String videoId) => Duration(milliseconds: _places[videoId] as int? ?? 0);

  /// Доля прослушанного, 0…1.
  double watched(Video video) {
    if (place(video.id) == Duration.zero && isFinished(video.id)) return 1;
    final all = video.duration?.inMilliseconds ?? 0;
    return all == 0 ? 0 : (place(video.id).inMilliseconds / all).clamp(0, 1).toDouble();
  }

  void _keepPlace() {
    final video = current, now = state.value;
    if (video == null || isOpening || now.videoId != video.id || now.isEnded) return;
    if (now.position < const Duration(seconds: 5) || source?.info.isLive == true) return;
    if (length > Duration.zero && now.position > length - _tail) return _finish(video.id);
    _kept = now.position;
    // Последние — в конце, самые давние забываются.
    final places = {..._places}..remove(video.id);
    places[video.id] = now.position.inMilliseconds;
    _memory['places'] = Map.fromEntries(places.entries.skip((places.length - _remembered).clamp(0, places.length)));
  }

  List<Object?> get _finished => switch (_memory['finished']) {
    final List<Object?> ids => ids,
    _ => const [],
  };

  /// Дослушан до конца.
  bool isFinished(String videoId) => _finished.contains(videoId);

  void _finish(String videoId) {
    _forget(videoId);
    final ids = [..._finished.where((id) => id != videoId), videoId];
    _memory['finished'] = ids.sublist((ids.length - _remembered).clamp(0, ids.length));
  }

  void _forget(String videoId) {
    _kept = Duration.zero;
    if (_places.containsKey(videoId)) _memory['places'] = {..._places}..remove(videoId);
  }

  @override
  void dispose() {
    _keepPlace();
    unawaited(_watching.cancel());
    unawaited(_turns.cancel());
    state.dispose();
    super.dispose();
  }
}
