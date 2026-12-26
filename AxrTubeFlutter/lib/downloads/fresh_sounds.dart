import 'dart:async';

import '../core/device.dart';
import '../core/saved_map.dart';
import '../feed/video.dart';
import '../feed/wording.dart';
import '../player/playback.dart';
import 'sound_library.dart';

/// На безлимитном Wi-Fi заранее качает звук новинок подписок.
class FreshSounds {
  FreshSounds({
    required this._feed,
    required this._library,
    required this._playback,
    required this._device,
    required this._memory,
    this.isSignedIn = _always,
    this.onNoRoom,
  });

  final void Function()? onNoRoom;

  static const _interval = Duration(minutes: 30), _minute = Duration(minutes: 1);
  static const _youngest = Duration(days: 3), _oldest = Duration(days: 7);
  static const _perChannel = 10, _longest = Duration(hours: 4);
  static const _pages = 6, _limit = 150, _remembered = 3000;

  /// Меньше этого свободно — новинки подождут.
  static const _room = 5 << 30;

  final Future<VideoPage> Function({String? after}) _feed;
  final SoundLibrary _library;
  final Playback _playback;
  final Device _device;
  final SavedMap _memory;
  final bool Function() isSignedIn;
  DateTime? _checkedAt;
  bool _isBusy = false;
  Timer? _timer;

  static bool _always() => true;

  bool get isOn => _memory['freshOff'] != true;
  set isOn(bool value) => _memory['freshOff'] = value ? null : true;

  /// Канал и его название: новинки этих каналов сами не качаются.
  Map<String, Object?> get skipped => switch (_memory['freshSkipped']) {
    final Map<String, Object?> map => map,
    _ => const {},
  };

  bool isSkipped(String channelId) => skipped.containsKey(channelId);

  /// Без названия канал снова качается.
  void skip(String channelId, String? title) => _memory['freshSkipped'] = {
    for (final MapEntry(:key, :value) in skipped.entries)
      if (key != channelId) key: value,
    channelId: ?title,
  };

  void skipNone() => _memory['freshSkipped'] = null;

  /// Работает, пока приложение живо, в том числе когда оно играет в фоне.
  void watch() {
    _timer ??= Timer.periodic(_minute, (_) => unawaited(run()));
    unawaited(run());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> run({DateTime? at}) async {
    final now = at ?? DateTime.now();
    if (_isBusy) return;
    _isBusy = true;
    try {
      _dropStale(now);
      final last = _checkedAt;
      if (!isOn || !isSignedIn() || (last != null && now.difference(last) < _interval)) return;
      if (!await _device.isUnmetered()) return;
      if (await _device.freeSpace() < _room) return onNoRoom?.call();
      final chosen = await _choose();
      _checkedAt = now;
      for (final video in chosen) {
        _library.download(video, isFresh: true);
      }
      // Удалённое человеком второй раз не качаем, поэтому помним всё, за что брались.
      final handled = {..._handled, for (final video in chosen) video.id}.toList();
      _memory['freshHandled'] = handled.sublist((handled.length - _remembered).clamp(0, handled.length));
    } on Exception {
      // Нет сети или YouTube не ответил: попробуем через минуту.
    } finally {
      _isBusy = false;
    }
  }

  Set<String> get _handled => switch (_memory['freshHandled']) {
    final List<Object?> ids => ids.whereType<String>().toSet(),
    _ => {},
  };

  Future<List<Video>> _choose() async {
    final handled = _handled, chosen = <Video>[], channels = <String, int>{};
    final room = _limit - _library.saved.where((sound) => sound.isFresh).length;
    String? next;
    for (var number = 0; number < _pages && chosen.length < room; number++) {
      final page = await _feed(after: next);
      for (final video in page.videos.where((video) => isWanted(video) && !handled.contains(video.id))) {
        final channel = video.channelId ?? video.channel, taken = channels[channel] ?? 0;
        if (taken >= _perChannel || chosen.any((other) => other.id == video.id)) continue;
        channels[channel] = taken + 1;
        chosen.add(video);
      }
      next = page.next;
      // Лента идёт от новых к старым.
      if (next == null || !page.videos.any(isFresh)) break;
    }
    return chosen.take(room.clamp(0, _limit)).toList();
  }

  static bool isFresh(Video video) {
    final age = Wording.age(video.published ?? '');
    return age != null && age <= _youngest;
  }

  /// У эфиров и премьер длительности нет: качать там пока нечего.
  static bool _hasGoodLength(Video video) => switch (video.duration) {
    final length? => length > Duration.zero && length <= _longest,
    _ => false,
  };

  bool isWanted(Video video) =>
      isFresh(video) &&
      _hasGoodLength(video) &&
      !video.isShort &&
      !video.isLive &&
      !video.isUpcoming &&
      !isSkipped(video.channelId ?? '') &&
      (video.progress ?? 0) < 0.5 &&
      _playback.place(video.id) == Duration.zero &&
      _library.progress(video.id) == null;

  /// Прослушанное и старое уходит само. То, что играет или стоит в очереди, не трогаем.
  void _dropStale(DateTime now) {
    final busy = {_playback.current?.id, for (final video in _playback.queue.videos) video.id};
    for (final sound in _library.saved.where((sound) => sound.isFresh && !busy.contains(sound.video.id))) {
      if (_playback.isFinished(sound.video.id) || now.difference(sound.savedAt) > _oldest) {
        _library.remove(sound.video.id);
      }
    }
  }
}
