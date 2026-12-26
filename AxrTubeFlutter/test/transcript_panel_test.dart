import 'dart:convert';
import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/core/json.dart';
import 'package:axrtube/transcript/transcript_panel.dart';
import 'package:axrtube/transcript/transcripts.dart';
import 'package:axrtube/transcript/web_vtt.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

Object _item(num seconds, String text) => {
  'macroMarkersPanelItemViewModel': {
    'item': {
      'timelineItemViewModel': {
        'contentItems': [
          {
            'transcriptSegmentViewModel': {'simpleText': text, 'timestamp': '0:01'},
          },
        ],
      },
    },
    'onTap': {
      'innertubeCommand': {
        'watchEndpoint': {'startTimeSeconds': seconds},
      },
    },
  },
};

void main() {
  late Directory folder;
  var status = 200, language = 'ru';
  List<List<Object>> pages = const [];
  final asked = <Map<String, Object?>>[], direct = <Uri>[];

  http.Response json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  final client = MockClient((request) async {
    if (request.url.path.endsWith('/get_panel')) {
      asked.add(jsonDecode(request.body) as Map<String, Object?>);
      if (status != 200) return http.Response('', status);
      final page = asked.length - 1;
      return json({
        'content': [
          ...pages.elementAtOrNull(page) ?? const [],
          if (page + 1 < pages.length)
            {
              'continuationItemRenderer': {
                'continuationEndpoint': {
                  'continuationCommand': {'token': 'дальше$page'},
                },
              },
            },
        ],
      });
    }
    if (request.url.path == '/api/timedtext') {
      direct.add(request.url);
      return http.Response.bytes(utf8.encode('WEBVTT\n\n00:01.000 --> 00:02.000\nПрямой'), 200);
    }
    return json({
      'playabilityStatus': {'status': 'OK'},
      'streamingData': {'hlsManifestUrl': 'https://media.test/a'},
      'captions': {
        'playerCaptionsTracklistRenderer': {
          'captionTracks': [
            {'baseUrl': 'https://www.youtube.com/api/timedtext?v=a&lang=$language', 'languageCode': language},
          ],
        },
      },
    });
  });

  setUp(() {
    folder = temporaryFolder();
    (status, language) = (200, 'ru');
    pages = [
      [_item(1.5, 'Привет, мир')],
    ];
    asked.clear();
    direct.clear();
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Transcripts transcripts({TranslateCues? translate}) =>
      Transcripts(InnerTube(client), saved: (_) => null, folder: folder, translate: translate);

  test('параметры те же, что собирает страница', () {
    expect(base64Decode(TranscriptPanel.params('dQw4w9WgXcQ')), [
      0xAA, 0x09, 15, 0x0A, 11, ...utf8.encode('dQw4w9WgXcQ'), 0x18, 0x02, //
    ]);
  });

  test('текст приходит панелью, прямой адрес не тревожим', () async {
    pages = [
      [_item(0, 'Первая страница')],
      [_item(7, 'Вторая страница')],
    ];
    final cues = await transcripts().of('a');
    expect(cues.map((cue) => cue.text), ['Первая страница', 'Вторая страница']);
    expect((cues.last.start, asked.last['continuation']), (const Duration(seconds: 7), 'дальше0'));
    expect(((asked.first['context']! as Map)['client'] as Map)['hl'], 'ru');
    expect(direct, isEmpty);
  });

  test('панель просит подождать: к прямому адресу не идём', () async {
    status = 429;
    final all = transcripts();
    await expectLater(all.of('a'), throwsA(isA<TooMany>()));
    await expectLater(all.of('b'), throwsA(isA<TooMany>()));
    expect((asked.length, direct.length), (1, 0));
  });

  test('пауза переживает перезапуск, а «Повторить» разрешает одну попытку', () async {
    status = 429;
    var now = DateTime(2026, 12, 26, 10);
    Transcripts launch() => Transcripts(
      InnerTube(client),
      saved: (_) => null,
      now: () => now,
      memory: SavedMap(File('${folder.path}/memory.json')),
    );
    await expectLater(launch().of('a'), throwsA(isA<TooMany>()));
    final again = launch();
    await expectLater(again.of('a'), throwsA(isA<TooMany>()));
    expect(asked.length, 1);
    now = now.add(const Duration(minutes: 1));
    again.allowOnce();
    await expectLater(again.of('a'), throwsA(isA<TooMany>()));
    again.allowOnce(); // сразу второй раз не считается
    await expectLater(again.of('a'), throwsA(isA<TooMany>()));
    expect(asked.length, 2);
  });

  test('панель пуста или сломалась: выручает прямой адрес', () async {
    pages = const [];
    expect((await transcripts().of('a')).single.text, 'Прямой');
    folder.listSync().forEach((file) => file.deleteSync());
    status = 400;
    expect((await transcripts().of('a')).single.text, 'Прямой');
  });

  test('английский текст переводит телефон, до этого виден язык ролика', () async {
    language = 'en';
    pages = [
      [_item(1, 'Hello & welcome')],
    ];
    final all = transcripts(translate: (_, texts) async => [for (final _ in texts) 'Привет & <всем>']);
    final renewed = all.renewed.first;
    expect((await all.of('a')).single.text, 'Hello & welcome');
    expect(await renewed, 'a');
    expect(((await all.of('a')).single.text, all.languageOf('a')), ('Привет & <всем>', 'ru'));
    // Перевод остался на телефоне, а YouTube о нём не спрашивали.
    expect((await transcripts().of('a')).single.text, 'Привет & <всем>');
    expect((asked.length, direct.length), (1, 0));
  });

  test('длинный кусок делится на реплики, в тишине последняя не висит', () {
    final text = List.filled(30, 'слово').join(' ');
    final cues = TranscriptPanel.cues([
      (start: Duration.zero, text: text),
      (start: const Duration(seconds: 60), text: 'Конец'),
    ]);
    expect(cues.every((cue) => cue.text.length <= 64 && cue.end > cue.start), isTrue);
    expect(cues.take(cues.length - 1).map((cue) => cue.text).join(' '), text);
    expect(cues[cues.length - 2].end, lessThan(const Duration(seconds: 25)));
    expect(cues.last.end - cues.last.start, const Duration(seconds: 1));
  });

  test('чего нет в ответе, того не показываем', () {
    expect(TranscriptPanel.read(const Json({'content': []})), isEmpty);
    final cues = [const Cue(start: Duration(milliseconds: 3661250), end: Duration(milliseconds: 3662000), text: 'а')];
    expect(WebVtt.read(WebVtt.text(cues)).single.start, cues.single.start);
  });
}
