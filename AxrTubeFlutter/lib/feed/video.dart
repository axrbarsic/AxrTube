/// Ролик в ленте.
class Video {
  const Video({
    required this.id,
    required this.title,
    this.channel = '',
    this.channelId,
    this.duration,
    this.views,
    this.published,
    this.isLive = false,
    this.isUpcoming = false,
    this.isShort = false,
    this.isMovie = false,
    this.progress,
  });

  factory Video.fromMap(Map<String, Object?> map) => Video(
    id: map['id']! as String,
    title: map['title'] as String? ?? '',
    channel: map['channel'] as String? ?? '',
    channelId: map['channelId'] as String?,
    duration: switch (map['seconds']) {
      final int seconds => Duration(seconds: seconds),
      _ => null,
    },
    views: map['views'] as int?,
    published: map['published'] as String?,
  );

  final String id, title, channel;
  final String? channelId;
  final Duration? duration;
  final int? views;

  /// Давность словами YouTube: «2 дня назад».
  final String? published;
  final bool isLive, isUpcoming, isShort, isMovie;

  /// Сколько просмотрено, 0…1.
  final double? progress;

  /// По ссылке ролик открывают, не зная названия; его сообщает уже плеер.
  Video named(String title, String channel) => Video.fromMap({...toMap(), 'title': title, 'channel': channel});

  Uri get cover => Uri.parse('https://i.ytimg.com/vi/$id/hqdefault.jpg');

  Map<String, Object?> toMap() => {
    'id': id,
    'title': title,
    'channel': channel,
    'channelId': channelId,
    'seconds': duration?.inSeconds,
    'views': views,
    'published': published,
  };
}

/// Страница ленты и код следующей.
class VideoPage {
  const VideoPage(this.videos, {this.next});

  final List<Video> videos;
  final String? next;
}
