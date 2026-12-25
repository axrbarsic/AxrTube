import 'dart:io';

import 'package:axrtube/core/device.dart';
import 'package:axrtube/home/voice_search.dart';
import 'package:axrtube/transcript/transcripts.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

void main() {
  group('голос', () {
    late FakeDevice device;
    late List<String?> queries;
    late VoiceSearch search;
    setUp(() {
      (device, queries) = (FakeDevice(), []);
      search = VoiceSearch(device, onQuery: queries.add);
    });

    testWidgets('запрос уходит сам после паузы, а не посреди фразы', (tester) async {
      search.start();
      device.voices.add((text: null, state: VoiceState.listening));
      device.voices.add((text: 'ночной', state: null));
      await tester.pump(const Duration(seconds: 1));
      device.voices.add((text: 'ночной джаз ', state: null));
      await tester.pump(const Duration(seconds: 1));
      expect(queries, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      expect((queries.single, device.voices.hasListener), ('ночной джаз', false));
    });

    testWidgets('ошибка в конце не теряет услышанного, отказ виден', (tester) async {
      search.start();
      device.voices.add((text: 'джаз', state: VoiceState.failed));
      expect((search.phase, search.canFinish, device.voices.hasListener), (VoicePhase.ready, true, false));
      search.finish();
      expect(queries, ['джаз']);
      search.start();
      device.voices.add((text: null, state: VoiceState.denied));
      expect((search.phase, device.voices.hasListener), (VoicePhase.denied, false));
      await tester.pump(const Duration(seconds: 2));
      expect(queries, ['джаз']);
    });
  });

  group('перевод', () {
    const head = 'WEBVTT\n\n00:01.000 --> 00:02.000\n';
    late Directory folder;
    var refuses = false, translations = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/captions') {
        if (request.url.queryParameters['tlang'] == null) return http.Response('${head}Hello', 200);
        translations++;
        return refuses
            ? http.Response('', 429)
            : http.Response('$headПривет', 200, headers: {'content-type': 'text/vtt; charset=utf-8'});
      }
      return http.Response(
        '{"playabilityStatus":{"status":"OK"},"streamingData":{"hlsManifestUrl":"https://media.test/a"},'
        '"captions":{"playerCaptionsTracklistRenderer":{"captionTracks":['
        '{"baseUrl":"https://www.youtube.com/captions","languageCode":"en"}]}}}',
        200,
      );
    });
    Transcripts transcripts() => Transcripts(InnerTube(client), saved: (_) => null, folder: folder);
    setUp(() => (folder, refuses, translations) = (temporaryFolder(), false, 0));
    tearDown(() => folder.deleteSync(recursive: true));

    test('английский текст переводится, второй раз перевод берётся с телефона', () async {
      final first = transcripts();
      expect(((await first.of('a')).single.text, first.languageOf('a')), ('Привет', 'ru'));
      expect((await transcripts().of('a')).single.text, 'Привет');
      expect(translations, 1);
    });

    test('перевод не дали: остаётся язык ролика, и на диск он не попадает', () async {
      refuses = true;
      final first = transcripts();
      expect(((await first.of('a')).single.text, first.languageOf('a')), ('Hello', 'en'));
      expect(folder.listSync(), isEmpty);
    });
  });
}
