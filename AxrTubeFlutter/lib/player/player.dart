import 'package:flutter/services.dart';

import '../youtube/source_resolver.dart';

/// Что сейчас делает плеер.
class PlayerState {
  const PlayerState({
    this.isPlaying = false,
    this.isLoading = false,
    this.position = Duration.zero,
    this.duration,
    this.error,
  });

  factory PlayerState.read(Map<Object?, Object?> data) => PlayerState(
    isPlaying: data['playing'] == true,
    isLoading: data['loading'] == true,
    position: Duration(milliseconds: data['position'] as int? ?? 0),
    duration: switch (data['duration']) {
      final int value => Duration(milliseconds: value),
      _ => null,
    },
    error: data['error'] as String?,
  );

  final bool isPlaying, isLoading;
  final Duration position;
  final Duration? duration;
  final String? error;
}

/// Плеер, каким его видят экраны. Сам он живёт в службе системы.
abstract interface class Player {
  Stream<PlayerState> get states;

  /// Громкость полос от басов к шипящим, 0…1: то, что слышно сейчас.
  Stream<List<double>> get spectrum;

  Future<void> open(PlayableSource source);
  Future<void> toggle();
  Future<void> seek(Duration position);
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
  Future<void> open(PlayableSource source) => _commands.invokeMethod('open', {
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
  Future<void> seek(Duration position) => _commands.invokeMethod('seek', position.inMilliseconds);
}
