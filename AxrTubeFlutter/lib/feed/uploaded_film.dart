import 'video.dart';

/// Целый фильм, который выложил обычный канал. Для YouTube это простой ролик без ценника
/// и рейтинга, поэтому узнаём его по длине и словам в заголовке и названии канала.
/// Подкасты, лекции, эфиры, документальные фильмы и разговоры о кино сюда не относятся.
abstract final class UploadedFilm {
  static const _shortest = Duration(hours: 1);

  /// Жанр в заголовке длинного ролика говорит сам за себя.
  static final _genre = _any(
    'триллер|боевик|мелодрам|детектив|комеди|драма|драмы|фэнтези|вестерн|ужасы|ужастик|thriller',
  );

  /// Эти слова бывают и в рассказах о кино.
  static final _cinema = _any('фильм|кино|сериал|movie|film');
  static final _aboutCinema = _any('истори|заняти|почему');
  static final _other = _any(
    'документал|documentar|подкаст|podcast|интервью|interview|обзор|разбор|рецензи|реакци|пересказ|лекци|lecture|'
    'аудио|audiobook|концерт|concert|саундтрек|soundtrack|эфир|стрим|stream|новост|кинокритик',
  );

  /// Только начало слова: `\b` в Dart не знает русских букв.
  static RegExp _any(String beginnings) => RegExp('(?<!\\p{L})(?:$beginnings)', unicode: true);

  static bool matches(Video video) {
    if ((video.duration ?? Duration.zero) < _shortest || video.isLive || video.isUpcoming) return false;
    final title = _plain(video.title), all = '$title | ${_plain(video.channel)}';
    if (_other.hasMatch(all)) return false;
    return _genre.hasMatch(title) || (_cinema.hasMatch(all) || _genre.hasMatch(all)) && !_aboutCinema.hasMatch(title);
  }

  static String _plain(String text) => text.toLowerCase().replaceAll('ё', 'е');
}
