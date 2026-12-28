import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/player/places.dart';
import 'package:axrtube/torrents/series.dart';
import 'package:axrtube/torrents/torrent.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

Torrent torrentOf(List<String> paths, {int size = 500 << 20}) => Torrent('a', 'Сериал', [
  for (final (index, path) in paths.indexed)
    (
      index: index,
      name: path.split('/').last,
      folder: path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '',
      size: size,
    ),
]);

(int?, int?, String) read(String path) {
  // Вторая серия нужна, чтобы раздача считалась сериалом.
  final all = torrentOf([path, 'zz/S99E999.mkv']).episodes;
  final one = all.firstWhere((episode) => episode.file.index == 0);
  return (one.season, one.number, one.title);
}

void main() {
  test('серия узнаётся по-разному названным файлам', () {
    expect(read('Show.S02E05.The.Name.1080p.WEB-DL.mkv'), (2, 5, 'The Name'));
    expect(read('Show 2x05 - Имя.avi'), (2, 5, 'Имя'));
    expect(read('Сезон 3/07. Дождь.mkv'), (3, 7, 'Дождь'));
    expect(read('Show/Season 1/Episode 12.mp4'), (1, 12, ''));
    expect(read('Сериал/2 сезон/Серия 4 (720p).mkv'), (2, 4, ''));
    expect(read('[Group] Anime - 103 [1080p][HEVC].mkv'), (null, 103, ''));
    expect(read('Show.s1.e09.x264.mkv'), (1, 9, ''));
    expect(read('14 серия.mkv'), (null, 14, ''));
  });

  test('год и качество номером серии не считаются', () {
    expect(read('Movie 2019 1080p.mkv').$2, isNull);
    expect(read('Movie.2160p.HDR.mkv').$2, isNull);
  });

  test('сотня серий встаёт по порядку, а не по буквам', () {
    final torrent = torrentOf([for (var number = 100; number > 0; number--) 'Серия $number.mkv']);
    expect(
      [for (final episode in torrent.episodes) episode.number],
      [for (var number = 1; number <= 100; number++) number],
    );
    expect(torrent.films.first.name, 'Серия 1.mkv');
  });

  test('большой фильм рядом с сериями их не прячет, а пробник уходит', () {
    final torrent = Torrent('a', 'Сериал', const [
      (index: 0, name: 'Movie.mkv', folder: 'Фильм', size: 20 << 30),
      (index: 1, name: 'S01E01.mkv', folder: '', size: 300 << 20),
      (index: 2, name: 'S01E01.sample.mkv', folder: '', size: 20 << 20),
    ]);
    expect([for (final file in torrent.films) file.name], ['S01E01.mkv', 'Movie.mkv']);
  });

  group('что смотреть дальше', () {
    late Places places;
    late Series series;

    setUp(() async {
      places = Places(SavedMap(File('${temporaryFolder().path}/places.json')));
      series = Series(torrentOf(['S01E01.mkv', 'S01E02.mkv', 'S02E01.Огонь.mkv']).episodes, places);
      await series.meet((file) async => 'film-${file.index}');
    });

    test('сначала первая, потом недосмотренная, потом следующая', () {
      expect((series.isStarted, series.next.number), (false, 1));
      places.keep('film-1', const Duration(minutes: 5));
      expect((series.isStarted, series.next.number), (true, 2));
      places.finish('film-1');
      expect((series.next.season, series.next.number), (2, 1));
    });

    test('поиск по номеру и по названию', () {
      expect(series.find('2').single.number, 2);
      expect(series.find('огонь').single.season, 2);
      expect(series.seasons, [1, 2]);
    });
  });
}
