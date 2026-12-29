import 'dart:convert';
import 'dart:io';
import 'dart:math';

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

void main() {
  late Directory folder;
  late Account account;
  setUp(() async {
    folder = temporaryFolder();
    final google = MockClient((_) async => http.Response('{"access_token":"a"}', 200));
    account = Account(DeviceSignIn(google), FakeDevice()..secrets['refresh'] = 'мой');
    await account.restore();
  });
  tearDown(() => folder.deleteSync(recursive: true));

  // Жмём как попало, сеть рвётся и медлит, а YouTube отвечает устаревшим. Когда всё стихло, экран и YouTube едины.
  test('хаос: после любых нажатий кнопка показывает то, что на YouTube', () async {
    Future<void> play(int seed) async {
      final dice = Random(seed), real = <String, String>{}, follows = <String, bool>{};
      Future<void> road() => Future<void>.delayed(Duration(microseconds: dice.nextInt(1500)));
      final client = MockClient((request) async {
        final endpoint = request.url.path.split('/v1/').last;
        final body = jsonDecode(request.body) as Map<String, Object?>;
        if (endpoint == 'next') {
          final id = body['videoId']! as String;
          // Ответ составлен раньше, чем дошёл.
          final answer = jsonEncode({
            'likeButtonRenderer': {
              'target': {'videoId': id},
              'likeStatus': real[id] ?? 'INDIFFERENT',
            },
            'subscribeButtonRenderer': {'channelId': 'UC$id', 'subscribed': follows['UC$id'] ?? false},
          });
          await road();
          return dice.nextInt(5) == 0 ? http.Response('', 403) : http.Response(answer, 200);
        }
        if (endpoint == 'guide' || endpoint == 'browse') return http.Response('{}', 200);
        await road();
        if (dice.nextInt(4) == 0) return http.Response('', 403);
        switch (endpoint) {
          case 'like/like' || 'like/dislike' || 'like/removelike':
            real[(body['target']! as Map<String, Object?>)['videoId']! as String] = switch (endpoint) {
              'like/like' => 'LIKE',
              'like/dislike' => 'DISLIKE',
              _ => 'INDIFFERENT',
            };
          case _:
            follows[(body['channelIds']! as List<Object?>).single! as String] = endpoint == 'subscription/subscribe';
        }
        await road();
        return http.Response('{}', 200);
      });
      final tubes = Channels(InnerTube(client, token: () async => 'мой'));
      final rates = Opinions(tubes, account, SavedMap(File('${folder.path}/o$seed.json')));
      final subs = Followed(tubes, account, SavedMap(File('${folder.path}/c$seed.json')));
      final going = <Future<Object?>>[];
      for (var step = 0; step < 25; step++) {
        final id = '${dice.nextInt(2)}';
        final (before, wasOn) = (rates.of(id), subs.contains('UC$id'));
        switch (dice.nextInt(5)) {
          case 0:
            going.add(rates.press(id, Rating.like));
            expect(rates.of(id), before == Rating.like ? Rating.none : Rating.like, reason: 'номер $seed');
          case 1:
            going.add(rates.press(id, Rating.dislike));
            expect(rates.of(id), before == Rating.dislike ? Rating.none : Rating.dislike, reason: 'номер $seed');
          case 2:
            going.add(subs.toggle(Channel(id: 'UC$id', title: id)).then((_) => null, onError: (_) => null));
            expect(subs.contains('UC$id'), wasOn != true, reason: 'номер $seed');
          case 3:
            going.addAll([rates.ask(id), subs.ask(id)]);
          case _:
            going.add(subs.refresh());
        }
        if (dice.nextBool()) await road();
      }
      await Future.wait(going);
      for (final id in ['0', '1']) {
        final shown = switch (rates.of(id)) {
          Rating.like => 'LIKE',
          Rating.dislike => 'DISLIKE',
          _ => 'INDIFFERENT',
        };
        expect(shown, real[id] ?? 'INDIFFERENT', reason: 'оценка, номер $seed');
        expect(subs.contains('UC$id') ?? false, follows['UC$id'] ?? false, reason: 'подписка, номер $seed');
      }
    }

    for (var first = 1; first <= 400; first += 20) {
      await Future.wait([for (var seed = first; seed < first + 20; seed++) play(seed)]);
    }
  });
}
