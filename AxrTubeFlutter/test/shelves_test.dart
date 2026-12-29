import 'dart:convert';

import 'package:axrtube/feed/feeds.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, Object?> _tile(String id) => {
  'tileRenderer': {
    'contentType': 'TILE_CONTENT_TYPE_VIDEO',
    'contentId': id,
    'metadata': {
      'tileMetadataRenderer': {
        'title': {'simpleText': id},
      },
    },
  },
};

List<Object?> _more(String? token) => [
  if (token != null)
    {
      'nextContinuationData': {'continuation': token},
    },
];

Map<String, Object?> _shelf(String title, List<String> ids, {String? next}) => {
  'shelfRenderer': {
    'headerRenderer': {
      'shelfHeaderRenderer': {
        'title': {
          'runs': [
            {'text': title},
          ],
        },
      },
    },
    'content': {
      'horizontalListRenderer': {
        'items': [for (final id in ids) _tile(id)],
        'continuations': _more(next),
      },
    },
  },
};

/// YouTube, у которого со входом страница разложена по полкам.
class _Tube {
  final asked = <String>[];
  bool isBroken = false;

  Object? _answer(Map<String, Object?> body) {
    final what = '${body['continuation'] ?? body['browseId'] ?? body['videoId'] ?? body['query']}';
    asked.add(what);
    return switch (what) {
      'FEwhat_to_watch' => {
        'sectionListRenderer': {
          'contents': [
            _shelf('Recommended', ['р1', 'р2'], next: 'реком'),
            _shelf('Recently uploaded', ['р2', 'н1'], next: 'недавние'),
            _shelf('Sitcoms and more', ['г0'], next: 'ситкомы'),
          ],
          'continuations': _more('полки'),
        },
      },
      'реком' => {
        'horizontalListContinuation': {
          'items': [_tile('р3')],
          'continuations': _more('реком2'),
        },
      },
      'реком2' => {
        'horizontalListContinuation': {
          'items': [_tile('р4')],
        },
      },
      'полки' => {
        'sectionListContinuation': {
          'contents': [
            _shelf('Family Guy episodes', [for (var index = 1; index <= 24; index++) 'г$index']),
            _shelf('AI', ['и1', 'и2'], next: 'ии'),
          ],
        },
      },
      'FEtopics_music' => {
        'sectionListRenderer': {
          'contents': [
            _shelf('Одни', ['м1', '', 'м2']),
            _shelf('Другие', ['м3']),
          ],
          'continuations': _more('ещё'),
        },
      },
      'ещё' => {
        'sectionListContinuation': {
          'contents': [
            _shelf('Третьи', ['м4']),
          ],
        },
      },
      'ролик' => {
        'contents': {
          'singleColumnWatchNextResults': {
            'pivot': {
              'sectionListRenderer': {
                'contents': [
                  _shelf('', ['ролик', 'свой']),
                ],
              },
            },
          },
          'twoColumnWatchNextResults': {
            'secondaryResults': {
              'a': [
                {
                  'compactVideoRenderer': {'videoId': 'общий'},
                },
              ],
            },
          },
        },
      },
      _ => {
        'a': [
          {
            'videoRenderer': {'videoId': 'найдено'},
          },
        ],
      },
    };
  }

  http.Client get client => MockClient((request) async {
    final isOwn = request.headers.containsKey('Authorization');
    if (isBroken && isOwn) return http.Response('{}', 400);
    return http.Response.bytes(
      utf8.encode(jsonEncode(_answer((jsonDecode(request.body) as Map).cast<String, Object?>()))),
      200,
    );
  });
}

String _ids(VideoPage page) => page.videos.map((video) => video.id).join(' ');

void main() {
  late _Tube tube;
  late Feeds feeds;
  setUp(() {
    tube = _Tube();
    feeds = Feeds(InnerTube(tube.client, token: () async => 'мой'));
  });

  test('Главная листает рекомендации, а тематических роликов даёт понемногу и вперемешку', () async {
    final pages = <VideoPage>[await feeds.home()];
    while (pages.last.next != null) {
      pages.add(await feeds.home(after: pages.last.next));
    }
    expect([for (final page in pages) _ids(page)], ['р1 р2 н1 р3', 'р4', 'г1 и1 г2 и2 г3']);
    expect(tube.asked, ['FEwhat_to_watch', 'реком', 'реком2', 'полки']);
  });

  test('темы со входом личные, полки вперемешку', () async {
    final first = await feeds.topic(HomeTopic.music), second = await feeds.topic(HomeTopic.music, after: first.next);
    expect((_ids(first), _ids(second), second.next), ('м1 м3 м2', 'м4', null));
  });

  test('личного раздела нет: общий, как у гостя', () async {
    tube.isBroken = true;
    expect(_ids(await feeds.topic(HomeTopic.news)), 'найдено');
    expect(_ids(await Feeds(InnerTube(tube.client)).topic(HomeTopic.news)), 'найдено');
    expect(tube.asked, ['news today', 'news today']);
  });

  test('похожие со входом свои, без входа и при отказе общие', () async {
    Future<String> related(InnerTube one) async =>
        [for (final video in (await WatchPages(one).of('ролик')).related) video.id].join(' ');
    final own = InnerTube(tube.client, token: () async => 'мой');
    expect(await related(own), 'свой');
    expect(await related(InnerTube(tube.client)), 'общий');
    tube.isBroken = true;
    expect(await related(own), 'общий');
  });
}
