import 'dart:async';

import 'package:flutter/services.dart';

import '../youtube/source_resolver.dart';

/// Что сейчас делает плеер.
class PlayerState {
  const PlayerState({
    this.isPlaying = false,
    this.isLoading = false,
    this.isEnded = false,
    this.videoId,
    this.buffered = Duration.zero,
    this.picture,
    this.position = Duration.zero,
    this.duration,
    this.traffic = 0,
    this.error,
  });

  factory PlayerState.read(Map<Object?, Object?> data) => PlayerState(
    isPlaying: data['playing'] == true,
    isLoading: data['loading'] == true,
    isEnded: data['ended'] == true,
    videoId: data['video'] as String?,
    buffered: Duration(milliseconds: data['buffered'] as int? ?? 0),
    picture: switch ((data['texture'], data['width'], data['height'])) {
      (final int texture, final int width, final int height) when width > 0 && height > 0 => (
        texture: texture,
        aspect: width / height,
      ),
      _ => null,
    },
    position: Duration(milliseconds: data['position'] as int? ?? 0),
    duration: switch (data['duration']) {
      final int value => Duration(milliseconds: value),
      _ => null,
    },
    traffic: data['traffic'] as int? ?? 0,
    error: data['error'] as String?,
  );

  final bool isPlaying, isLoading, isEnded;

  /// Какой ролик открыт в службе: она живёт дольше экрана.
  final String? videoId;
  final Duration position, buffered;

  /// Картинка, если она есть у источника.
  final ({int texture, double aspect})? picture;
  final Duration? duration;

  /// Сколько байт пришло из сети на этот ролик.
  final int traffic;
  final String? error;
}

/// Плеер, каким его видят экраны. Сам он живёт в службе системы.
abstract interface class Player {
  Stream<PlayerState> get states;

  /// Громкость полос от басов к шипящим, 0…1: то, что слышно сейчас.
  Stream<List<double>> get spectrum;

  /// Нажаты «следующий» (`true`) или «прошлый» на блокировке либо наушниках.
  Stream<bool> get turns;

  Future<void> open(PlayableSource source, {Duration start = Duration.zero});
  Future<void> toggle();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);
}

class SystemPlayer implements Player {
  static const _commands = MethodChannel('axrtube/player');
  static const _states = EventChannel('axrtube/player/state');
  static const _spectrum = EventChannel('axrtube/spectrum');

  @override
  late final Stream<PlayerState> states = _states.receiveBroadcastStream().map(
    (event) => PlayerState.read(event as Map<Object?, Object?>),
  );

  @override
  late final Stream<List<double>> spectrum = _spectrum.receiveBroadcastStream().map((event) => event as List<double>);

  @override
  late final Stream<bool> turns = _listenForTurns();

  Stream<bool> _listenForTurns() {
    final turns = StreamController<bool>.broadcast();
    _commands.setMethodCallHandler((call) async {
      if (call.method == 'turn') turns.add(call.arguments == 'next');
    });
    return turns.stream;
  }

  @override
  Future<void> open(PlayableSource source, {Duration start = Duration.zero}) => _commands.invokeMethod('open', {
    'id': source.info.videoId,
    'start': start.inMilliseconds,
    'url': '${source.url}',
    'agent': source.agent,
    'mime': source.isHls ? 'application/x-mpegURL' : null,
    'title': source.info.title,
    'artist': source.info.channel,
    'artwork': 'https://i.ytimg.com/vi/${source.info.videoId}/hqdefault.jpg',
  });

  @override
  Future<void> toggle() => _commands.invokeMethod('toggle');

  @override
  Future<void> stop() => _commands.invokeMethod('stop');

  @override
  Future<void> setSpeed(double speed) => _commands.invokeMethod('speed', speed);

  @override
  Future<void> seek(Duration position) => _commands.invokeMethod('seek', position.inMilliseconds);
}
