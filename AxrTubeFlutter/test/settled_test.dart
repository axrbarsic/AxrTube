import 'dart:async';

import 'package:axrtube/transcript/transcripts.dart';
import 'package:axrtube/transcript/web_vtt.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

void main() => test('ожидание перевода заканчивается вместе с переводом', () async {
  final answer = Completer<List<String>?>(), folder = temporaryFolder();
  addTearDown(() => folder.deleteSync(recursive: true));
  final english = [const Cue(start: Duration.zero, end: Duration(seconds: 2), text: 'Hello there, my friend.')];
  final player = MockClient(
    (request) async => request.url.path.endsWith('/player')
        ? http.Response(playerWithCaptions, 200)
        : http.Response(WebVtt.text(english), 200),
  );
  final transcripts = Transcripts(
    InnerTube(player),
    saved: (_) => null,
    folder: folder,
    translate: (_, _) => answer.future,
  );
  expect((await transcripts.of('a')).single.text, english.single.text);
  final waiting = transcripts.settled('a');
  answer.complete(['Привет, мой друг.']);
  await waiting.timeout(const Duration(seconds: 3));
  expect((await transcripts.of('a')).single.text, 'Привет, мой друг.');
  await transcripts.settled('a').timeout(const Duration(seconds: 1));
});

const playerWithCaptions = '''
{"playabilityStatus": {"status": "OK"}, "streamingData": {"hlsManifestUrl": "https://t.test/live.m3u8"}, "captions": {"playerCaptionsTracklistRenderer": {"captionTracks": [
  {"baseUrl": "https://t.test/captions", "languageCode": "en", "kind": "asr", "name": {"simpleText": "English"}}]}}}
''';
