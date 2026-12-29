import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:axrtube/account/account.dart';
import 'package:axrtube/account/device_sign_in.dart';
import 'package:axrtube/channel/channel.dart';
import 'package:axrtube/channel/channels.dart';
import 'package:axrtube/channel/followed.dart';
import 'package:axrtube/channel/opinions.dart';
import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

/// YouTube с памятью: принимает оценки и подписки, отвечает с задержкой, а то и устаревшим.
class Tube {
  final sent = <String>[];
  Object? likeStatus = 'INDIFFERENT';
  bool isFollowed = false;
  int status = 200;

  /// Каналы ленты подписок: её авторов YouTube зовёт именами.
  List<String> authors = [];

  /// Пока не отпустят, ответ на вопрос или решение не приходит.
  Completer<void>? questions, answers;

  late final client = MockClient((request) async {
    final endpoint = request.url.path.split('/v1/').last;
    http.Response json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
    switch (endpoint) {
      case 'next':
        final now = {
          'likeButtonRenderer': {
            'target': {'videoId': 'v'},
            'likeStatus': ?likeStatus,
          },
          'subscribeButtonRenderer': {'channelId': 'UC1', 'subscribed': isFollowed},
        };
        await questions?.future;
        return status == 200 ? json(now) : http.Response('', status);
      case 'guide':
        return json({});
      case 'browse':
        return json({
          'items': [
            for (final name in authors)
              {
                'tileRenderer': {
                  'metadata': {
                    'tileMetadataRenderer': {
                      'lines': [
                        {
                          'lineRenderer': {
                            'items': [
                              {
                                'lineItemRenderer': {
                                  'text': {
                                    'runs': [
                                      {
                                        'text': name.substring(1),
                                        'navigationEndpoint': {
                                          'browseEndpoint': {'browseId': name, 'canonicalBaseUrl': '/$name'},
                                        },
                                      },
                                    ],
                                  },
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
          ],
        });
    }
    sent.add(endpoint);
    await answers?.future;
    return http.Response('{}', status);
  });
}

void main() {
  late Directory folder;
  late Tube tube;
  late Account account;
  setUp(() async {
    folder = temporaryFolder();
    tube = Tube();
    account = Account(DeviceSignIn(tube.client), FakeDevice()..secrets['refresh'] = 'мой');
    await account.restore();
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Channels channels() => Channels(InnerTube(tube.client, token: () async => 'мой'));
  Opinions opinions() => Opinions(channels(), account, SavedMap(File('${folder.path}/opinions.json')));
  Followed followed() => Followed(channels(), account, SavedMap(File('${folder.path}/channels.json')));
  const channel = Channel(id: 'UC1', title: 'Канал');

  group('оценка', () {
    test('ставится с первого нажатия, даже если YouTube ещё не ответил, и его старый ответ её не гасит', () async {
      tube.questions = Completer();
      final mine = opinions(), asking = mine.ask('v');
      final pressing = mine.press('v', Rating.like);
      expect(mine.of('v'), Rating.like, reason: 'кнопка загорается сразу');
      expect(await pressing, isTrue);
      tube.questions!.complete();
      await asking;
      expect((mine.of('v'), tube.sent.join()), (Rating.like, 'like/like'));
    });

    test('неизвестная отметка, которая на YouTube уже стоит, от нажатия не снимается', () async {
      tube.likeStatus = 'LIKE';
      final mine = opinions();
      await mine.press('v', Rating.like);
      expect((mine.of('v'), tube.sent.join()), (Rating.like, 'like/like'));
    });

    test('сбой вопроса не мешает поставить, а частые нажатия доходят последним решением', () async {
      tube.status = 500;
      final mine = opinions();
      await mine.ask('v');
      tube
        ..status = 200
        ..answers = Completer();
      final first = mine.press('v', Rating.like);
      expect(mine.of('v'), Rating.like);
      final second = mine.press('v', Rating.like), third = mine.press('v', Rating.dislike);
      expect(mine.of('v'), Rating.dislike);
      tube.answers!.complete();
      expect((await first, await second, await third), (true, null, null));
      expect(tube.sent, ['like/like', 'like/dislike']);
    });

    test('при отказе возвращается то, что было, и это не навсегда', () async {
      tube.likeStatus = 'LIKE';
      final mine = opinions();
      await mine.ask('v');
      tube.status = 403;
      expect(await mine.press('v', Rating.like), isFalse);
      expect(mine.of('v'), Rating.like);
      tube.status = 200;
      expect(await mine.press('v', Rating.like), isTrue);
      expect(mine.of('v'), Rating.none);
    });

    test('видна после перезапуска, а после выхода из аккаунта забыта', () async {
      await opinions().press('v', Rating.dislike);
      final fresh = opinions();
      expect(fresh.of('v'), Rating.dislike);
      await account.signOut();
      expect((fresh.of('v'), opinions().of('v')), (null, null));
    });

    test('ответ без оценки ничего не утверждает', () async {
      tube.likeStatus = null;
      final mine = opinions();
      await mine.ask('v');
      expect(mine.of('v'), isNull);
    });
  });

  group('подписка', () {
    test('с первого нажатия в обе стороны, кнопка меняется сразу', () async {
      final mine = followed();
      tube.answers = Completer();
      final first = mine.toggle(channel);
      expect(mine.contains('UC1'), isTrue);
      final second = mine.toggle(channel);
      expect(mine.contains('UC1'), isFalse);
      tube.answers!.complete();
      expect((await first, await second), (false, null));
      expect(tube.sent, ['subscription/subscribe', 'subscription/unsubscribe']);
    });

    test('неизвестная подписка нажатием не отменяется', () async {
      tube.isFollowed = true;
      final mine = followed();
      expect(mine.contains('UC1'), isNull);
      expect(await mine.toggle(channel), isTrue);
      expect(tube.sent, ['subscription/subscribe']);
    });

    test('вход при запуске узнанного не стирает', () async {
      await followed().toggle(channel);
      final late = Account(DeviceSignIn(tube.client), FakeDevice()..secrets['refresh'] = 'мой');
      final mine = Followed(channels(), late, SavedMap(File('${folder.path}/channels.json')));
      await late.restore();
      expect(mine.contains('UC1'), isTrue);
    });

    test('имя из ленты и номер из плеера — один канал', () async {
      final mine = followed()..meet('@one', 'UC1');
      await mine.toggle(const Channel(id: '@one', title: 'Канал'));
      expect((mine.contains('UC1'), mine.contains('@one')), (true, true));
      await mine.toggle(channel);
      expect((mine.contains('UC1'), mine.contains('@one'), mine.channels.length), (false, false, 0));
    });

    test('ответ YouTube, спрошенный до нажатия, подписку не отменяет', () async {
      tube.questions = Completer();
      final mine = followed(), asking = mine.ask('v');
      await mine.toggle(channel);
      tube.questions!.complete();
      await asking;
      expect(mine.contains('UC1'), isTrue);
    });

    test('обновлённый список не спорит с только что решённым', () async {
      final mine = followed();
      await mine.toggle(channel);
      await mine.refresh();
      expect((mine.contains('UC1'), mine.channels.length), (true, 1), reason: 'в ленте его ещё нет');
      await mine.toggle(channel);
      await mine.refresh();
      expect((mine.contains('UC1'), mine.channels.length), (false, 0));
    });

    test('отказ возвращает прежнее', () async {
      tube.status = 403;
      final mine = followed();
      await expectLater(mine.toggle(channel), throwsA(isA<Refused>()));
      expect((mine.contains('UC1'), mine.channels.length), (null, 0));
    });

    test('гость подписывается на устройстве, и список для этого не нужен', () async {
      await account.signOut();
      final mine = followed();
      expect(mine.contains('UC1'), isFalse);
      expect(await mine.toggle(channel), isTrue);
      expect((mine.contains('UC1'), followed().contains('UC1'), tube.sent.length), (true, true, 0));
    });
  });
}
