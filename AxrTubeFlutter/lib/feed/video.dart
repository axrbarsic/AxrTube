import '../cinema/cinema_file.dart';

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
    this.isPlaylist = false,
    this.channelPicture,
    this.picture,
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
    isShort: map['short'] == true,
    isPlaylist: map['playlist'] == true,
    picture: _link(map['picture']),
    channelPicture: _link(map['channelPicture']),
    progress: map['progress'] as double?,
  );

  static Uri? _link(Object? text) => text is String ? Uri.tryParse(text) : null;

  final String id, title, channel;
  final String? channelId;
  final Duration? duration;
  final int? views;

  /// Давность словами YouTube: «2 дня назад».
  final String? published;
  final bool isLive, isUpcoming, isShort, isMovie;

  /// Карточка плейлиста: [id] — номер самого плейлиста.
  final bool isPlaylist;

  final Uri? channelPicture;

  /// Обложка, если её адрес нельзя составить по номеру ролика.
  final Uri? picture;

  /// Сколько просмотрено, 0…1.
  final double? progress;

  /// По ссылке ролик открывают, не зная названия; его сообщает уже плеер.
  Video named(String title, String channel) => Video.fromMap({...toMap(), 'title': title, 'channel': channel});

  /// На странице канала его названия в карточках нет, а очереди и закачкам оно нужно.
  Video of(String channelId, String channel) => Video.fromMap({...toMap(), 'channelId': channelId, 'channel': channel});

  /// У скачанного просмотры и давность быстро устаревают, поэтому их не показывают.
  Video get timeless => Video.fromMap({...toMap(), 'views': null, 'published': null});

  Uri _cover(String name) => Uri.parse('https://i.ytimg.com/vi/$id/$name.jpg');

  /// От большей к меньшей: крупная есть не у каждого ролика.
  List<Uri> get covers => isPlaylist || isCinema(id)
      ? [?picture]
      : [?picture, _cover('hq720'), _cover('sddefault'), _cover('hqdefault'), _cover('mqdefault')];

  /// Обложка карточки боевого режима: около 14 КБ.
  List<Uri> get lightCovers => isPlaylist || isCinema(id) ? [?picture] : [_cover('mqdefault'), _cover('hqdefault')];

  Uri get link => Uri.parse('https://www.youtube.com/watch?v=$id');

  /// Для Shorts, найденных поиском: сам он их почти не помечает.
  Video get asShort => Video.fromMap({...toMap(), 'short': true});

  Map<String, Object?> toMap() => {
    'id': id,
    'title': title,
    'channel': channel,
    'channelId': channelId,
    'seconds': duration?.inSeconds,
    'views': views,
    'published': published,
    if (isShort) 'short': true,
  };

  /// Вместе с видом карточки: по этой записи лента показывается без сети.
  Map<String, Object?> toCard() => {
    ...toMap(),
    if (isPlaylist) 'playlist': true,
    'picture': ?picture?.toString(),
    'channelPicture': ?channelPicture?.toString(),
    'progress': ?progress,
  };
}

/// Страница ленты и код следующей.
class VideoPage {
  const VideoPage(this.videos, {this.next});

  final List<Video> videos;
  final String? next;
}
