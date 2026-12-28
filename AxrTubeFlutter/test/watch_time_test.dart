import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/transcript/transcript_book.dart';
import 'package:axrtube/transcript/web_vtt.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:axrtube/watch/watch_reports.dart';
import 'package:axrtube/watch/watch_time.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

void main() {
  late Directory folder;
  late FakePlayer player;
  late Settings settings;
  late Playback playback;
  late List<http.Request> sent;
  var place = 'https://s.youtube.com/api/stats';
  String? token;
  var refuses = false;
  var questions = 0;

  setUp(() {
    (refuses, questions) = (false, 0);
    (folder, player, sent, token, place) = (
      temporaryFolder(),
      FakePlayer(),
      [],
      'мой',
      'https://s.youtube.com/api/stats',
    );
    final memory = SavedMap(File('${folder.path}/settings'));
    settings = Settings(memory);
    playback = Playback(
      player: player,
      settings: settings,
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async => sourceOf(id),
      saved: (_) => null,
      pageOf: (_) async => const WatchPage(),
      sponsorsOf: (_, _) async => const [],
      memory: memory,
    );
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/player')) {
        questions++;
        if (refuses) return http.Response('', 400);
        return http.Response(
          '{"playbackTracking":{"videostatsPlaybackUrl":{"baseUrl":"$place/playback?ei=1&docid=свой"},'
          '"videostatsWatchtimeUrl":{"baseUrl":"$place/watchtime?ei=1"}}}',
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path.contains('stats')) sent.add(request);
      return http.Response('', 204);
    });
    WatchTime(playback, settings, WatchReports(client, InnerTube(client, token: () async => token), memory));
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> say(String id, int seconds, {required bool isPlaying}) async {
    player.say(
      PlayerState(
        videoId: id,
        isPlaying: isPlaying,
        position: Duration(seconds: seconds),
      ),
    );
    await pumpEventQueue();
  }

  test('просмотр уходит в историю отрезками: на паузе и при смене ролика', () async {
    await playback.open(video('a'));
    await say('a', 5, isPlaying: true);
    await say('a', 60, isPlaying: false);
    await say('a', 90, isPlaying: true);
    await playback.open(video('b'));
    await pumpEventQueue();
    expect(sent.map((request) => request.url.pathSegments.last), ['playback', 'watchtime', 'watchtime']);
    final [start, first, second] = sent.map((request) => request.url.queryParameters).toList();
    expect((start['docid'], start['ei']), ('свой', '1'));
    expect((first['st'], first['et'], second['st'], second['et']), ('0.000', '60.000', '60.000', '90.000'));
    expect(first['cpn'], second['cpn']);
    expect(sent.first.headers['Authorization'], 'Bearer мой');
  });

  test('ролик попадает в историю через десять секунд, не дожидаясь паузы', () async {
    await playback.open(video('a'));
    await say('a', 5, isPlaying: true);
    expect(sent, isEmpty);
    await say('a', 12, isPlaying: true);
    await say('a', 60, isPlaying: true);
    expect([for (final request in sent) request.url.pathSegments.last], ['playback', 'watchtime']);
    await say('a', 140, isPlaying: true);
    expect((sent.length, sent.last.url.queryParameters['st']), (3, '12.000'));
  });

  test('сайт отклонил вход: отметка идёт по запасному адресу, лишний раз не спрашиваем', () async {
    refuses = true;
    for (final id in ['a', 'b']) {
      await playback.open(video(id));
      await say(id, 5, isPlaying: true);
      await say(id, 60, isPlaying: false);
    }
    expect(sent.map((request) => (request.url.pathSegments.last, request.url.queryParameters['docid'])), [
      ('playback', 'a'),
      ('watchtime', 'a'),
      ('playback', 'b'),
      ('watchtime', 'b'),
    ]);
    // По разу на каждый сервер, и только при первом ролике.
    expect((questions, sent.first.url.host), (2, 'www.youtube.com'));
  });

  test('без входа, при выключенной истории и на чужой адрес ничего не уходит', () async {
    token = null;
    await playback.open(video('a'));
    await say('a', 5, isPlaying: true);
    await say('a', 60, isPlaying: false);
    token = 'мой';
    settings.keepsHistory = false;
    await playback.open(video('b'));
    await say('b', 5, isPlaying: true);
    await say('b', 60, isPlaying: false);
    settings.keepsHistory = true;
    place = 'https://youtube.com.evil.test/api/stats';
    await playback.open(video('c'));
    await say('c', 5, isPlaying: true);
    await say('c', 60, isPlaying: false);
    expect(sent, isEmpty);
  });

  test('качество и язык звука доходят до плеера и переживают смену ролика', () async {
    await playback.open(video('a'));
    settings
      ..quality = 720
      ..soundLanguage = 'en';
    await playback.open(video('b'));
    expect((player.qualities.first, player.qualities.last), (null, 720));
    expect((player.sounds.first, player.sounds.last), ('ru', 'en'));
  });

  test('дорожки читаются из ответа службы', () {
    final state = PlayerState.read({
      'pictures': [
        {'height': 1920, 'label': 1080},
      ],
      'sounds': [
        {'language': 'ru', 'name': 'русский', 'original': true, 'selected': false},
      ],
    });
    expect(state.pictures.single, (height: 1920, label: 1080));
    expect(state.sounds.single, (language: 'ru', name: 'русский', isOriginal: true, isSelected: false));
  });

  test('стенограмма в Markdown: оглавление, ссылки на место, знаки разметки не ломают текст', () {
    final book = TranscriptBook.of(video('a', title: 'Раз [два]'), code: 'ru-RU', const [
      Cue(start: Duration(seconds: 65), end: Duration(seconds: 70), text: 'Слово *звезда*'),
    ]);
    final text = book.markdown(at: DateTime.utc(2026, 12, 24, 10));
    expect(text, startsWith('# Раз \\[два\\]\n'));
    expect(text, contains('- Язык: Русский\n- Длительность: 10:00\n- Создано: 2026-12-24T10:00:00Z'));
    expect(text, contains('- [Раздел 1, 01:05](#'));
    expect(text, contains('### [01:05](https://www.youtube.com/watch?v=a&t=65s)\n\nСлово \\*звезда\\*'));
  });
}
