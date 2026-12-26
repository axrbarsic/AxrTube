import 'package:axrtube/feed/uploaded_film.dart';
import 'package:axrtube/feed/video.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (channel, title, minutes, isFilm) in const [
    ('Movie Lab', 'КИЛЛИАН МЁРФИ В ЛЕДЕНЯЩЕМ КРОВЬ ТРИЛЛЕРЕ! Побег', 86, true),
    ('Грань закона', 'Батлер и Фокс в топовом боевике', 108, true),
    ('Кинотеатр', 'Каменный ручей', 95, true),
    ('Канал', 'ФИЛЬМ ПРО ОГРАБЛЕНИЕ БАНКА В ИСТОРИИ | Триллер', 87, true),
    ('Movie Lab', 'Трейлер: триллер года', 3, false),
    ('TERRA CORE', 'Австралия | Документальный фильм | 4K', 66, false),
    ('Школа', 'История кино. Занятие №1', 150, false),
    ('Канал', 'Подкаст: лучшие триллеры года', 120, false),
    ('Популярная политика', 'Закрытый эфир. Декабрь', 82, false),
    ('Канал', 'Чернобыль, самая полная версия', 564, false),
  ]) {
    test('${isFilm ? 'фильм' : 'не фильм'}: $title', () {
      final video = Video(
        id: 'v',
        title: title,
        channel: channel,
        duration: Duration(minutes: minutes),
      );
      expect(UploadedFilm.matches(video), isFilm);
    });
  }
}
