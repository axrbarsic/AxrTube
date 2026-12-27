import '../feed/video.dart';
import '../player/player.dart';
import '../player/receiver.dart';

/// Что телевизор рассказывает телефону о своём экране.
class TvNews {
  const TvNews({
    this.video,
    this.isPlaying = false,
    this.isLoading = false,
    this.isEnded = false,
    this.position = Duration.zero,
    this.buffered = Duration.zero,
    this.duration,
    this.problem,
  });

  /// `null`, если это не рассказ телевизора.
  static TvNews? read(Object? json) => switch (json) {
    {'position': final int position, 'buffered': final int buffered} => TvNews(
      video: switch (json['video']) {
        final Map<String, Object?> map when map['id'] is String => Video.fromMap(map),
        _ => null,
      },
      isPlaying: json['playing'] == true,
      isLoading: json['loading'] == true,
      isEnded: json['ended'] == true,
      position: Duration(milliseconds: position),
      buffered: Duration(milliseconds: buffered),
      duration: switch (json['duration']) {
        final int value => Duration(milliseconds: value),
        _ => null,
      },
      problem: json['problem'] as String?,
    ),
    _ => null,
  };

  final Video? video;
  final bool isPlaying, isLoading, isEnded;
  final Duration position, buffered;
  final Duration? duration;
  final String? problem;

  Map<String, Object?> toMap() => {
    'video': video?.toMap(),
    'playing': isPlaying,
    'loading': isLoading,
    'ended': isEnded,
    'position': position.inMilliseconds,
    'buffered': buffered.inMilliseconds,
    'duration': duration?.inMilliseconds,
    'problem': problem,
  };

  /// Тот же рассказ глазами экранов телефона. [since] — сколько прошло с тех пор: между ответами время идёт само.
  PlayerState toState(ReceiverStage stage, {Duration since = Duration.zero}) {
    final now = isPlaying && !isLoading ? position + since : position, end = duration;
    return PlayerState(
      videoId: video?.id,
      isPlaying: isPlaying,
      isLoading: isLoading,
      isEnded: isEnded,
      position: end != null && now > end ? end : now,
      buffered: buffered,
      duration: end,
      error: problem,
      receiver: Receiver(stage, '', isApp: true),
    );
  }
}
