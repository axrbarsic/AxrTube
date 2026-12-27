import 'dart:io';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/cinema/cinema.dart';
import 'package:axrtube/cinema/cinema_file.dart';
import 'package:axrtube/cinema/cinema_link.dart';
import 'package:axrtube/cinema/veil.dart';
import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/tv/tv_host.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';
import 'neighbours_test.dart' show hash, until;
import 'tv_test.dart' show Room;

/// Система без Wi-Fi: помнит, о чём просили.
class PaperLink implements CinemaLink {
  final lent = <Map<String, Object?>>[];
  int ends = 0;
  String? refusal;

  @override
  Future<Map<Object?, Object?>?> pick() async => {
    'uri': 'content://files/1',
    'name': 'Some.Movie.2024.1080p.mkv',
    'size': 9 << 30,
    'duration': 7200000,
  };
  @override
  Future<Map<Object?, Object?>> host() async =>
      refusal == null ? {'name': 'DIRECT-xy', 'secret': 'пароль', 'frequency': 5180} : throw Unavailable(refusal!);
  @override
  Future<Map<Object?, Object?>> door() async => {'port': 41000, 'key': 'дверь'};
  @override
  Future<void> unhost() async {}
  @override
  Future<Map<Object?, Object?>> lend(Map<String, Object?> what) async {
    lent.add(what);
    return {'address': '10.0.0.7', 'port': 4000, 'key': 'разовый', 'frequency': 5180};
  }

  @override
  Future<void> unlend() async => ends++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Cinema cinema(PaperLink link, {String key = 'общий'}) => Cinema(
    link,
    SavedMap(File('${temporaryFolder().path}/cinema.json')),
    hash: hash,
    keyOf: () => key,
    pause: Duration.zero,
  );

  test('имя файла читается как название, номер один и тот же', () async {
    final films = cinema(PaperLink()), film = (await films.pick())!;
    expect((film.title, isCinema(film.id), isCinema('dQw4w9WgXcQ')), ('Some Movie 2024 1080p', true, false));
    expect((await films.pick())!.id, film.id);
    expect(film.video.covers, isEmpty);
    expect('${films.source(film.id).url}', 'content://files/1');
    expect(films.source(film.id).canKeep, isFalse);
  });

  test('пароль по Bluetooth прочтёт только свой', () async {
    const secret = {'secret': 'пароль сети'};
    final hidden = await const Veil('общий', hash).hide(secret);
    expect('$hidden', isNot(contains('пароль')));
    expect(await const Veil('общий', hash).open(hidden), secret);
    expect(await const Veil('чужой', hash).open(hidden), isNull);
  });

  test('фильм уходит на телевизор: сеть, раздача, источник; другой ролик раздачу кончает', () async {
    final tvLink = PaperLink(), phoneLink = PaperLink(), tvFilms = cinema(tvLink), films = cinema(phoneLink);
    final tv = Room(isTv: true), phone = Room(), film = (await films.pick())!;
    final host = TvHost(tv.services.playback, cinema: tvFilms), remote = phone.services.tv..lendFilm = films.lend;
    await remote.connect(host.obey, showsOwn: true);
    await phone.services.playback.watch(film.video);
    expect(phone.services.playback.problem, isNull);
    expect((phoneLink.lent.single['name'], phoneLink.lent.single['uri']), ('DIRECT-xy', 'content://files/1'));
    expect(tv.services.playback.current?.id, film.id);
    expect(tvFilms.source(film.id).url.scheme, 'axrfilm');
    expect((tvFilms.source(film.id).url.host, tvFilms.source(film.id).url.port), ('10.0.0.7', 4000));
    films.stopLending();
    films.stopLending();
    expect(phoneLink.ends, 1);
    await remote.setSound('#1');
    expect(tv.player.sounds.last, '#1');
    expect(tv.services.settings.soundLanguage, isNot('#1'));
    remote.dispose();
  });

  test('старый телевизор и отказ Wi-Fi Direct объясняются словами', () async {
    final films = cinema(PaperLink()), film = (await films.pick())!;
    expect(films.lend(film.id, (_) async => null), throwsA(isA<Unavailable>()));
    final tv = Room(isTv: true), broken = cinema(PaperLink()..refusal = 'занято');
    final host = TvHost(tv.services.playback, cinema: broken);
    expect(films.lend(film.id, host.obey), throwsA(predicate((error) => '$error'.contains('занято'))));
    expect(films.lend('film-чужой', host.obey), throwsA(predicate((error) => '$error'.contains('другом телефоне'))));
  });

  test('о файле не спрашивают ни YouTube, ни базу вставок', () async {
    final asked = <Uri>[], folder = temporaryFolder();
    final services = Services(
      device: FakeDevice(folder),
      player: FakePlayer(),
      client: MockClient((request) async {
        asked.add(request.url);
        return http.Response('', 404);
      }),
      folder: folder,
    );
    final film = (await cinema(PaperLink()).pick())!;
    services.cinema; // Своя полка пуста: ролик не найдётся, но и в сеть не пойдёт.
    await services.playback.watch(film.video);
    await until(() => !services.playback.isOpening);
    await services.transcripts.of(film.id);
    await services.playback.next();
    expect([
      for (final url in asked)
        if (!url.path.contains('visitor')) '$url',
    ], isEmpty);
  });
}
