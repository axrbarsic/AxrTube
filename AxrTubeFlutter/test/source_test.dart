import 'dart:convert';

import 'package:axrtube/core/json.dart';
import 'package:axrtube/youtube/client_profile.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:axrtube/youtube/player_info.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:axrtube/youtube/video_link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const id = 'dQw4w9WgXcQ';

Map<String, Object?> answer({String? hls, List<Map<String, Object?>> files = const []}) => {
  'responseContext': {'visitorData': 'гость'},
  'playabilityStatus': {'status': 'OK'},
  'videoDetails': {'videoId': id, 'title': 'Песня', 'author': 'Канал', 'lengthSeconds': '213'},
  'streamingData': {'hlsManifestUrl': ?hls, 'adaptiveFormats': files},
};

Map<String, Object?> sound(int itag, int bitrate, {bool? original, String? language}) => {
  'itag': itag,
  'mimeType': 'audio/webm; codecs="opus"',
  'bitrate': bitrate,
  'url': 'https://media.test/$itag?clen=1000',
  if (original != null) 'audioTrack': {'audioIsDefault': original, 'id': ?language},
};

/// YouTube, который отвечает каждому клиенту своё и помнит, что у него спросили.
class FakeTube {
  FakeTube(this.answers, {this.refused = const {}});

  final Map<String, Object?> answers;
  final Set<String> refused;
  final asked = <String>[];
  final ranges = <String?>[];

  late final client = MockClient((request) async {
    if (request.method == 'GET') {
      ranges.add(request.headers['Range']);
      return http.Response('', refused.contains(request.url.path) ? 403 : 206);
    }
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final sender = Json(body).at(['context', 'client']);
    final name = sender['clientName'].string!;
    asked.add(sender['visitorData'].exists ? '$name со знакомством' : name);
    final reply = answers[name];
    return reply == null
        ? http.Response('{}', 400)
        : http.Response(jsonEncode(reply), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  });

  late final resolver = SourceResolver(InnerTube(client), client);
}

void main() {
  test('понимает ссылки YouTube и отбрасывает чужие', () {
    for (final link in [
      id,
      'https://www.youtube.com/watch?v=$id&t=10',
      'youtu.be/$id?si=x',
      'https://m.youtube.com/shorts/$id',
      'https://music.youtube.com/watch?v=$id',
    ]) {
      expect(videoIdFrom(link), id, reason: link);
    }
    for (final link in ['', 'привет', 'https://example.com/watch?v=$id', 'https://youtu.be/']) {
      expect(videoIdFrom(link), isNull, reason: link);
    }
  });

  test('первый клиент знакомится и спрашивает второй раз', () async {
    final tube = FakeTube({'VISIONOS': answer(hls: 'https://media.test/master')});
    final source = await tube.resolver.resolve(id);
    expect(source.isHls, isTrue);
    expect(source.info.duration, const Duration(seconds: 213));
    expect(tube.asked, ['VISIONOS', 'VISIONOS со знакомством']);
  });

  test('для звука берёт лучшую исходную дорожку и проверяет её середину', () async {
    final tube = FakeTube({
      'VISIONOS': answer(
        hls: 'https://media.test/master',
        files: [sound(1, 50, original: true), sound(2, 130, original: true), sound(3, 900, original: false)],
      ),
    });
    final source = await tube.resolver.resolve(id, audioOnly: true);
    expect(source.url.path, '/2');
    expect(tube.ranges, ['bytes=500-501']);
  });

  test('русский звук важнее оригинала, без него звучит оригинал', () {
    PlayerInfo info(List<Map<String, Object?>> files) => PlayerInfo.read(Json(answer(files: files)), id);
    final english = sound(1, 130, original: true, language: 'en.4');
    final german = sound(2, 900, original: false, language: 'de.3'),
        russian = sound(3, 90, original: false, language: 'ru.3');
    expect(info([english, german, russian]).audio()?.itag, 3);
    expect(info([english, german]).audio()?.itag, 1);
  });

  test('отклонённый адрес заменяет источником другого клиента', () async {
    final tube = FakeTube(
      {
        'VISIONOS': answer(hls: 'https://media.test/bad'),
        'ANDROID_VR': answer(files: [sound(4, 100)]),
      },
      refused: {'/bad'},
    );
    expect((await tube.resolver.resolve(id, audioOnly: true)).url.path, '/4');
  });

  test('причину отказа называет первый клиент', () async {
    final closed = {
      'playabilityStatus': {'status': 'ERROR', 'reason': 'Ролик удалён'},
    };
    final tube = FakeTube({'VISIONOS': closed});
    await expectLater(
      tube.resolver.resolve(id),
      throwsA(isA<Unavailable>().having((error) => error.message, 'причина', 'Ролик удалён')),
    );
  });

  test('«не бот ли вы»: старый код посетителя забывается, с новым ролик открывается', () async {
    var visitor = 'первый';
    final asked = <String?>[];
    final client = MockClient((request) async {
      final sent = Json(jsonDecode(request.body)).at(['context', 'client', 'visitorData']).string;
      asked.add(sent);
      final reply = sent != null && sent != visitor
          ? {
              'playabilityStatus': {'status': 'LOGIN_REQUIRED', 'reason': 'Sign in to confirm you’re not a bot'},
            }
          : {
              ...answer(hls: 'https://media.test/master'),
              'responseContext': {'visitorData': visitor},
            };
      return http.Response(jsonEncode(reply), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final tube = InnerTube(client);
    await tube.player(id, ClientProfile.web);
    visitor = 'второй';
    asked.clear();
    // Другой клиент, чтобы не получить готовый ответ.
    expect((await tube.player(id, ClientProfile.vision)).hls, isNotNull);
    expect((asked.first, asked.last), ('первый', 'второй'));
  });

  test('чужой ролик и зашифрованные адреса не играют', () {
    final other = answer(hls: 'https://media.test/x')..['videoDetails'] = {'videoId': 'aaaaaaaaaaa'};
    expect(() => PlayerInfo.read(Json(other), id), throwsA(isA<Unavailable>()));
    final locked = answer(files: [sound(1, 50)..remove('url')]);
    expect(() => PlayerInfo.read(Json(locked), id), throwsA(isA<Unavailable>()));
  });
}
