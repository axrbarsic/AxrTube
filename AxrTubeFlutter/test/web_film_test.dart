import 'package:axrtube/cinema/web_film.dart';
import 'package:axrtube/core/json.dart';
import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/tv/tv_news.dart';
import 'package:axrtube/web/web_cast.dart';
import 'package:axrtube/web/web_memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:io';

import 'neighbours_test.dart' show until;
import 'tv_test.dart' show PaperTv, Room;
import 'web_test.dart' show PaperPane;

/// Страница без движка: помнит просьбы.
class CastPane extends PaperPane {
  @override
  void ask() => asked.add('ask');
  @override
  void calm() => asked.add('calm');
  final passed = <String>[];
  @override
  void pass(String word) => passed.add(word);
}

Map<String, Object?> said({
  String what = 'full',
  String url = 'https://cdn.org/a.m3u8',
  String kind = 'hls',
  String page = 'https://kino.org/f?id=1',
  bool locked = false,
  String mark = '',
  double at = 61.5,
}) => {
  'mark': mark,
  'what': what,
  'url': url,
  'kind': kind,
  'page': page,
  'pulled': true,
  'at': at,
  'live': false,
  'locked': locked,
  'title': 'Кино',
  'agent': 'Safari',
  'cookie': 'who=me',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('слова для сайта те же, что у браузера', () {
    final far = WebFind.read(Json(said()))!;
    expect(far.film!.headers, {
      'User-Agent': 'Safari',
      'Referer': 'https://kino.org/',
      'Origin': 'https://kino.org',
      'Cookie': 'who=me',
    });
    final near = WebFind.read(Json(said(url: 'https://kino.org/a.mp4', kind: 'file')))!;
    expect(near.film!.headers['Referer'], 'https://kino.org/f?id=1');
    expect(near.film!.headers.containsKey('Origin'), isFalse);
    expect((far.at.inMilliseconds, far.site), (61500, 'kino.org'));
    expect(WebFind.read(Json(said(url: 'blob:https://kino.org/1')))!.canSend, isFalse);
    expect(WebFind.read(const Json({'what': 'full'})), isNull);
    expect(
      WebFind.read(Json(said(page: 'https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ?x=1')))!.youTube,
      'dQw4w9WgXcQ',
    );
  });

  test('записка читается обратно, а чужое в ней не проходит', () {
    final film = WebFind.read(Json(said()))!.film!, again = WebFilm.read(film.toMap())!;
    expect((again.url, again.kind), (film.url, WebKind.hls));
    expect(again.headers, film.headers);
    expect(WebFilm.read({'web': 'file:///etc/hosts', 'kind': 'file'}), isNull);
    expect(WebFilm.read({'web': 'https://a.org/1', 'kind': 'иное'}), isNull);
    final odd = WebFilm.read({
      'web': 'https://a.org/1',
      'kind': 'file',
      'headers': {'Host': 'b', 'Referer': 'a\r\nX: 1', 'Cookie': 'c=1'},
    })!;
    expect(odd.headers, {'Cookie': 'c=1'});
  });

  test('вид видео узнаётся по началу, когда адрес молчит', () async {
    WebFilm film(String url) => WebFilm(url: Uri.parse(url), kind: WebKind.file);
    var asked = 0;
    final client = MockClient((request) async {
      asked++;
      return switch (request.url.path) {
        '/list' => http.Response('#EXTM3U\n', 200),
        '/cut' => http.Response('', 200, headers: {'content-type': 'application/dash+xml'}),
        '/bad' => throw const SocketException('нет'),
        _ => http.Response('....ftypmp42', 200),
      };
    });
    final kinds = <WebKind>[];
    for (final path in ['list', 'cut', 'bad', 'get']) {
      final one = film('https://a.org/$path');
      await one.look(client);
      kinds.add(one.kind);
    }
    expect(kinds, [WebKind.hls, WebKind.dash, WebKind.file, WebKind.file]);
    await film('https://a.org/x.mp4').look(client);
    expect(asked, 4, reason: 'про понятный адрес не спрашиваем');
  });

  group('полный экран', () {
    late Room phone;
    late PaperTv paper;
    late CastPane pane;
    late WebCast cast;
    late WebMemory memory;

    Iterable<Map<String, Object?>> shown() => paper.orders.where((one) => one['do'] == 'film' || one['do'] == 'open');

    Future<void> start({bool isNear = true}) async {
      phone = Room();
      paper = PaperTv();
      pane = CastPane();
      memory = WebMemory(SavedMap(File('${phone.folder.path}/web.json')));
      phone.device.secrets['refresh'] = 'r';
      await phone.services.account.restore();
      phone.services.memory['accountKey'] = 'общий';
      if (isNear) await phone.services.tv.connect(paper.tell);
      paper.orders.clear();
      final mine = cast = WebCast(phone.services, pane, memory), room = phone;
      addTearDown(() async {
        mine.dispose();
        await room.services.tv.disconnect(stops: false);
      });
    }

    test('видео уходит на телевизор с того же места, и телевизор его открывает', () async {
      await start();
      pane.onFilm!(said());
      await pumpEventQueue();
      expect(pane.asked, ['calm']);
      final order = shown().last;
      expect((order['do'], order['at']), ('film', 61500));
      expect('$order', isNot(contains('who=me')), reason: 'вход на сайт идёт только под шифром');
      expect('$order', isNot(contains('cdn.org')));

      final tv = Room(isTv: true);
      tv.device.secrets['refresh'] = 'r';
      await tv.services.account.restore();
      tv.services.memory['accountKey'] = 'общий';
      await tv.services.tvHost.obey(order);
      await pumpEventQueue();
      expect(tv.services.playback.problem, isNull);
      expect(tv.player.opened, isNotEmpty);
      final source = tv.services.playback.source!;
      expect((source.url, source.isHls), (Uri.parse('https://cdn.org/a.m3u8'), true));
      expect(source.headers!['Cookie'], 'who=me');
    });

    test('без телевизора и с выключенной отправкой всё остаётся на телефоне', () async {
      await start(isNear: false);
      pane.onFilm!(said());
      await pumpEventQueue();
      expect(pane.asked, isEmpty);
      expect(phone.services.playback.current, isNull);
      await start();
      memory.fullOnTv = false;
      pane.onFilm!(said());
      await pumpEventQueue();
      expect(shown(), isEmpty);
      expect(cast.canSend, isTrue, reason: 'кнопка остаётся');
      cast.press();
      expect(pane.asked, ['ask']);
      pane.onFilm!(said(what: 'told'));
      await pumpEventQueue();
      expect(shown().single['do'], 'film');
    });

    test('вставка YouTube открывается как обычный ролик, защищённое и спрятанное объясняются', () async {
      await start();
      pane.onFilm!(
        said(url: 'blob:https://www.youtube.com/1', kind: '', page: 'https://www.youtube.com/embed/dQw4w9WgXcQ'),
      );
      await pumpEventQueue();
      expect((shown().single['do'], (shown().single['video']! as Map)['id']), ('open', 'dQw4w9WgXcQ'));
      pane.asked.clear();
      pane.onFilm!(said(locked: true));
      await pumpEventQueue();
      pane.onFilm!(said(url: ''));
      await pumpEventQueue();
      expect(pane.asked, isEmpty, reason: 'на сайте видео играет дальше');
      expect(shown().length, 1);
    });

    group('страница и телевизор вровень', () {
      Future<void> play({int at = 70, bool isPlaying = true, String? id}) async {
        final video = phone.services.playback.current!;
        paper.news = TvNews(
          video: id == null ? video : Video(id: id, title: id),
          isPlaying: isPlaying,
          position: Duration(seconds: at),
        );
        phone.services.tv.wakeUp();
        await pumpEventQueue();
      }

      Future<void> send([String mark = 'м', String url = 'https://cdn.org/a.m3u8']) async {
        pane.onFilm!(said(mark: mark, url: url));
        await pumpEventQueue();
      }

      List<Object?> told() => [for (final one in paper.orders) one['do']];

      test('страница не закрывается, молчит и повторяет за телевизором', () async {
        await start();
        await send();
        expect(pane.asked, isEmpty, reason: 'полный экран остаётся');
        expect(pane.passed.last, 'tie:{"mark":"м","plays":false,"at":61.5}');
        await play();
        expect(pane.passed.last, startsWith('tie:{"mark":"м","plays":true,"at":70'));
        await play(at: 71, isPlaying: false);
        expect(pane.passed.last, startsWith('tie:{"mark":"м","plays":false,"at":71'));
      });

      test('пауза, пуск и перемотка на странице уходят на телевизор, чужие нет', () async {
        await start();
        await send();
        await play();
        paper.orders.clear();
        pane.onFilm!(said(what: 'pause', mark: 'чужой'));
        pane.onFilm!(said(what: 'pause', mark: 'м'));
        await Future<void>.delayed(const Duration(milliseconds: 450));
        expect(told(), ['pause']);
        await play(isPlaying: false);
        pane.onFilm!(said(what: 'play', mark: 'м'));
        pane.onFilm!(said(what: 'seek', mark: 'м', at: 300));
        await pumpEventQueue();
        expect(told(), ['pause', 'play', 'seek']);
        expect(paper.orders.last['to'], 300000);
      });

      test('короткая остановка перед пуском телевизор не дёргает', () async {
        await start();
        await send();
        await play();
        paper.orders.clear();
        pane.onFilm!(said(what: 'pause', mark: 'м'));
        pane.onFilm!(said(what: 'play', mark: 'м'));
        await Future<void>.delayed(const Duration(milliseconds: 450));
        expect(told(), isEmpty);
      });

      test('вышли из полного экрана: телевизор освобождается, страница продолжает с его места', () async {
        await start();
        await send();
        await play(at: 200);
        pane.onFilm!(said(what: 'small', mark: 'м'));
        await pumpEventQueue();
        expect(told(), contains('stop'));
        expect(pane.passed.last, startsWith('free:{"at":200'));
        expect(phone.services.playback.current, isNull);
      });

      test('следующее видео уходит само, даже если прежнее ещё отправлялось', () async {
        await start();
        pane.onFilm!(said(mark: '1'));
        pane.onFilm!(said(mark: '2', url: 'https://cdn.org/b.m3u8'));
        pane.onFilm!(said(mark: '3', url: 'https://cdn.org/c.m3u8'));
        await pumpEventQueue();
        final source = phone.services.cinema.source(phone.services.playback.current!.id);
        expect(source.url, Uri.parse('https://cdn.org/c.m3u8'));
        expect(pane.passed.last, startsWith('tie:{"mark":"3"'));
      });

      test('с пульта закрыли: страница снова сама по себе', () async {
        await start();
        await send();
        await play(at: 90);
        paper.news = const TvNews();
        phone.services.tv.wakeUp();
        await until(() => pane.passed.last.startsWith('free'));
      });
    });

    test('рамка сама о видео не знает: берём то, что сказал вложенный плеер', () async {
      await start();
      pane.onFilm!(said(what: 'seen'));
      expect(cast.canSend, isTrue);
      pane.onFilm!(const {'what': 'full'});
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await pumpEventQueue();
      expect(shown().last['do'], 'film');
      cast.leave();
      expect(cast.canSend, isFalse);
    });
  });
}
