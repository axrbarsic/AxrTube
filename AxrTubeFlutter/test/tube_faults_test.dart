import 'dart:convert';
import 'dart:io';

import 'package:axrtube/account/account.dart';
import 'package:axrtube/account/device_sign_in.dart';
import 'package:axrtube/channel/channels.dart';
import 'package:axrtube/channel/followed.dart';
import 'package:axrtube/core/json.dart';
import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/feed/playlist_reader.dart';
import 'package:axrtube/feed/feeds.dart';
import 'package:axrtube/feed/wording.dart';
import 'package:axrtube/youtube/client_profile.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:axrtube/youtube/retry.dart';
import 'package:flutter_test/flutter_test.dart' hide Retry;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);

void main() {
  setUp(() => Retry.pause = Duration.zero);

  test('сбой сервера повторяется трижды, отказ и просьба не частить — нет', () async {
    for (final (status, asks) in [(503, 3), (408, 3), (404, 1), (429, 1)]) {
      var asked = 0;
      final work = Retry.run('проба', () async {
        asked++;
        throw HttpFailure(status);
      });
      await expectLater(work, throwsA(isA<HttpFailure>()));
      expect(asked, asks, reason: '$status');
    }
    var asked = 0;
    expect(await Retry.run('проба', () async => ++asked < 2 ? throw const SocketException('нет') : 'есть'), 'есть');
  });

  test('открытый плейлист гостю отдаёт сайт, личные списки просят войти', () async {
    String? sender;
    Feeds feeds(String? token) => Feeds(
      InnerTube(
        MockClient((request) async {
          sender = Json(jsonDecode(request.body)).at(['context', 'client', 'clientName']).string;
          return _json({});
        }),
        token: () async => token,
      ),
    );
    await feeds(null).playlist('PL1');
    expect(sender, 'WEB');
    await feeds('мой').playlist('PL1');
    expect(sender, 'TVHTML5');
    await expectLater(feeds(null).playlist('WL'), throwsA(isA<SignInRequired>()));
  });

  test('код посетителя живёт, пока телефон в той же сети', () async {
    var network = 'en0', given = 0;
    final sent = <String?>[];
    final tube = InnerTube(
      MockClient((request) async {
        sent.add(Json(jsonDecode(request.body)).at(['context', 'client', 'visitorData']).string);
        return _json({
          'responseContext': {'visitorData': 'гость ${++given}'},
          'playabilityStatus': {'status': 'OK'},
          'videoDetails': {'title': 'Р'},
          'streamingData': {'hlsManifestUrl': 'https://media.test/m'},
        });
      }),
      networkName: () async => network,
    );
    await tube.player('a', ClientProfile.vision);
    sent.clear();
    await tube.player('b', ClientProfile.vision);
    expect(sent.first, isNotNull);
    network = 'en0 utun4';
    sent.clear();
    await tube.player('c', ClientProfile.vision);
    expect(sent.first, isNull);
  });

  test('канал по имени находится поиском, но только при точном совпадении', () async {
    String address = '/@Имя';
    final channels = Channels(
      InnerTube(
        MockClient(
          (request) async => request.url.path.endsWith('resolve_url')
              ? _json({})
              : request.url.path.endsWith('search')
              ? _json({
                  'channelRenderer': {
                    'channelId': 'UC7',
                    'longBylineText': {
                      'runs': [
                        {
                          'text': 'Имя',
                          'navigationEndpoint': {
                            'browseEndpoint': {'canonicalBaseUrl': address},
                          },
                        },
                      ],
                    },
                  },
                })
              : _json({}),
        ),
      ),
    );
    expect((await channels.open('@имя')).$1.id, 'UC7');
    address = '/@другое';
    await expectLater(channels.open('@имя'), throwsA(isA<Unavailable>()));
  });

  test('встроенные списки и давность в незнакомой карточке', () {
    final lists = PlaylistReader.playlists(
      const Json({
        'specialCollectionRenderer': {
          'collectionId': 'LL',
          'title': {'simpleText': 'Понравившиеся'},
          'totalCountText': {'simpleText': '1 234 видео'},
        },
      }),
    );
    expect(lists.first.id, 'WL');
    final list = lists.last;
    expect((list.id, list.title), ('LL', 'Понравившиеся'));
    expect(list.channel, contains('1234'));
    const card = Json({
      'title': {'simpleText': 'Что было 2 дня назад'},
      'bylineText': {'simpleText': '3 дня назад'},
    });
    expect(Wording.ageIn(card), '3 дня назад');
  });

  test('подписка: чего нет в списке, то неизвестно, а узнанное переживает перезапуск', () async {
    final folder = Directory.systemTemp.createTempSync('axr'), file = File('${folder.path}/channels.json');
    addTearDown(() => folder.deleteSync(recursive: true));
    final client = MockClient(
      (_) async => _json({
        'subscribeButtonRenderer': {'channelId': 'UC1', 'subscribed': true},
      }),
    );
    final account = Account(DeviceSignIn(client), FakeDevice()..secrets['refresh'] = 'мой');
    await account.restore();
    Followed followed() => Followed(Channels(InnerTube(client, token: () async => 'мой')), account, SavedMap(file));
    final first = followed();
    expect(first.contains('UC1'), isNull);
    await first.ask('UC1', 'v');
    expect(first.contains('UC1'), isTrue);
    expect(followed().contains('UC1'), isTrue);
    expect(followed().contains('UC2'), isNull);
  });
}
