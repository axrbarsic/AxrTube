import '../player/playback.dart';
import '../settings/settings.dart';
import 'uploaded_film.dart';
import 'video.dart';
import 'wording.dart';

/// Что человек попросил не показывать в лентах. Историю, поиск и страницы каналов
/// эти правила не трогают: туда заходят за конкретным роликом.
class FeedVisibility {
  const FeedVisibility(this._settings, this._playback);

  final Settings _settings;
  final Playback _playback;

  bool shows(Video video) =>
      (_settings.showMovies || !video.isMovie) && !(_settings.hideWatched && _playback.isFinished(video.id));

  /// Для ленты, которую составляет YouTube: там прячем и фильмы, выложенные обычными каналами.
  /// На канал из подписок человек подписался сам, его ролики остаются.
  bool showsPicked(Video video) => shows(video) && (_settings.showMovies || !UploadedFilm.matches(video));
}

/// Фильтры вкладки «Подписки».
enum SubscriptionFilter {
  all('Все'),
  today('Сегодня'),
  videos('Видео'),
  shorts('Shorts'),
  live('Трансляции');

  const SubscriptionFilter(this.title);
  final String title;

  bool matches(Video video, {required DateTime now}) => switch (this) {
    all => true,
    today => _isToday(video, now),
    videos => !video.isShort && !video.isLive,
    shorts => video.isShort,
    live => video.isLive,
  };

  static bool _isToday(Video video, DateTime now) {
    final age = Wording.age(video.published ?? '');
    if (age == null) return false;
    final date = now.subtract(age);
    return (date.year, date.month, date.day) == (now.year, now.month, now.day);
  }
}
