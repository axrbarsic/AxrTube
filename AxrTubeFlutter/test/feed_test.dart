import 'dart:convert';

import 'package:axrtube/core/json.dart';
import 'package:axrtube/feed/feed_reader.dart';
import 'package:axrtube/feed/feeds.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/feed/wording.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Json json(String text) => Json(jsonDecode(text));

Video? card(String kind, String body) => FeedReader.page(json('{"contents":[{"$kind":$body}]}')).videos.firstOrNull;

String tile({
  List<List<String>> lines = const [
    ['Канал'],
  ],
  String extra = '',
  String action = '{"watchEndpoint":{"videoId":"tv"}}',
}) {
  final rows = [
    for (final row in lines)
      {
        'lineRenderer': {
          'items': [
            for (final text in row)
              {
                'lineItemRenderer': {
                  'text': {'simpleText': text},
                },
              },
          ],
        },
      },
  ];
  return '{"contentType":"TILE_CONTENT_TYPE_VIDEO","contentId":"tv","onSelectCommand":$action,'
      '"metadata":{"tileMetadataRenderer":{"title":{"simpleText":"Ролик"},"lines":${jsonEncode(rows)}}}$extra}';
}

String lockup(List<String> rows) =>
    '{"rendererContext":{"commandContext":{"onTap":{"innertubeCommand":{"watchEndpoint":{"videoId":"l"}}}}},'
    '"metadata":{"lockupMetadataViewModel":{"title":{"content":"Новый"},"metadata":{"contentMetadataViewModel":'
    '{"metadataRows":[${rows.map((row) => '{"metadataParts":[{"text":{"content":"$row"}}]}').join(',')}]}}}}}';

void main() {
  test('числа и длительность в любой записи', () {
    const views = {
      '1.5K views': 1500,
      '2.3M views': 2300000,
      '1,604,532 views': 1604532,
      '1,2 тыс. просмотров': 1200,
      '1\u00A0234\u00A0567 просмотров': 1234567,
      'нет': null,
    };
    views.forEach((text, number) => expect(Wording.number(text), number, reason: text));
    expect(Wording.duration('1:03:33'), const Duration(seconds: 3813));
    expect(Wording.duration('LIVE'), isNull);
    expect(Wording.clock(const Duration(seconds: 3813)), '1:03:33');
    expect([11, 1200, 2340000].map(Wording.views), ['11 просмотров', '1,2 тыс. просмотров', '2,3 млн просмотров']);
  });

  test('возраст ролика по надписи', () {
    const ages = {
      '5h ago': 5,
      '2 days ago': 48,
      'Streamed 3 hours ago': 3,
      '3 дня назад': 72,
      '40 минут назад': 0,
      'вчера': 24,
      '2 months ago': 60 * 24,
      '3 месяца назад': 90 * 24,
      '2 недели назад': 14 * 24,
      '10 дней назад': 240,
      '12K views': null,
    };
    ages.forEach((text, hours) => expect(Wording.age(text)?.inHours, hours, reason: text));
  });

  test('обычная карточка сайта', () {
    final video = card(
      'gridVideoRenderer',
      '{"videoId":"abc","title":{"runs":[{"text":"Первая "},{"text":"часть"}]},'
          '"shortBylineText":{"runs":[{"text":"Канал","navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}}]},'
          '"thumbnailOverlays":[{"thumbnailOverlayTimeStatusRenderer":{"text":{"simpleText":"3:00"},"style":"SHORTS"}}],'
          '"viewCountText":{"simpleText":"1,604 views"},"publishedTimeText":{"simpleText":"2 года назад"}}',
    )!;
    expect((video.id, video.title, video.channel, video.channelId), ('abc', 'Первая часть', 'Канал', 'UC1'));
    expect((video.views, video.published, video.isShort), (1604, '2 года назад', true));
  });

  test('ТВ-карточка: строки читаются по смыслу', () {
    final apart = card(
      'tileRenderer',
      tile(
        lines: [
          ['Канал 24'],
          ['39K views', '5h ago'],
        ],
      ),
    )!;
    expect((apart.channel, apart.views, apart.published), ('Канал 24', 39000, '5h ago'));
    final joined = card(
      'tileRenderer',
      tile(
        lines: [
          ['Канал'],
          ['5 views • 2 days ago'],
        ],
      ),
    )!;
    expect((joined.views, joined.published), (5, '2 days ago'));
    final short = card('tileRenderer', tile(action: '{"innertubeCommand":{"reelWatchEndpoint":{"videoId":"s"}}}'))!;
    expect((short.id, short.isShort), ('s', true));
  });

  test('ролики для спонсоров и реклама в ленту не попадают, фильмы помечены', () {
    expect(
      card(
        'tileRenderer',
        tile(
          lines: [
            ['Канал'],
            ['members only'],
          ],
        ),
      ),
      isNull,
    );
    final movie = tile(extra: ',"badge":{"metadataBadgeRenderer":{"style":"BADGE_STYLE_TYPE_YPC"}}');
    expect(card('tileRenderer', movie)!.isMovie, isTrue);
    expect(card('adSlotRenderer', '{"videoRenderer":{"videoId":"ad"}}'), isNull);
  });

  test('новая карточка сайта', () {
    final video = card('lockupViewModel', lockup(['Канал', '12 тыс. просмотров', '3 дня назад']))!;
    expect((video.title, video.channel, video.views, video.published), ('Новый', 'Канал', 12000, '3 дня назад'));
    expect(card('lockupViewModel', lockup(['12 тыс. просмотров']))!.channel, '');
  });

  test('повторы убираются, код продолжения находится', () {
    final page = FeedReader.page(
      json(
        '{"a":[{"videoRenderer":{"videoId":"1"}},{"videoRenderer":{"videoId":"1"}},{"videoRenderer":{"videoId":"2"}}],'
        '"b":{"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"дальше"}}}}}',
      ),
    );
    expect((page.videos.map((video) => video.id).join(), page.next), ('12', 'дальше'));
  });

  test('личная лента идёт с ключом входа и без открытого ключа', () async {
    late http.Request seen;
    final client = MockClient((request) async {
      seen = request;
      return http.Response('{}', 200);
    });
    await Feeds(InnerTube(client, token: () async => 'мой')).subscriptions();
    expect(seen.headers['Authorization'], 'Bearer мой');
    expect(seen.url.queryParameters.containsKey('key'), isFalse);
    expect(Json(jsonDecode(seen.body)).at(['context', 'client', 'clientName']).string, 'TVHTML5');
    await Feeds(InnerTube(client)).home();
    expect(seen.headers.containsKey('Authorization'), isFalse);
  });

  test('подсказки поиска', () {
    expect(Feeds.readSuggestions('window.google.ac.h(["ко",[["кот",0],["кофе",0]],{}])'), ['кот', 'кофе']);
    expect(Feeds.readSuggestions('ошибка'), isEmpty);
  });
}
