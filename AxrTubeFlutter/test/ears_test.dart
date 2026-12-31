import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/dub/dub.dart';
import 'package:axrtube/dub/dub_note.dart';
import 'package:axrtube/dub/ears.dart';
import 'package:axrtube/dub/heard.dart';
import 'package:axrtube/dub/interpreter.dart';
import 'package:axrtube/dub/voice_pack.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/transcript/transcripts.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'dub_test.dart' show PaperVoice, settle;
import 'fakes.dart';

class PaperEars implements EarLink {
  String? spoken = 'en';
  var pieces = ['0\t400\t0\tHello\n500\t900\t0\tthere.\n', '', '5000\t5400\t0\tGood\n5500\t5900\t0\tbye.\n'];
  bool isWhole = true;
  int stops = 0;
  final asked = <(String, String)>[];
  late void Function(String id, String words) say;

  @override
  Future<String?> language(String path, String folder) async => spoken;
  @override
  Future<bool> hear(String id, String path, String folder, String model, String language) async {
    asked.add((model, language));
    for (final piece in pieces) {
      say(id, piece);
      await settle();
    }
    return isWhole;
  }

  @override
  Future<void> stop() async => stops++;
  @override
  set onHeard(void Function(String id, String words) listener) => say = listener;
}

void main() {
  group('расслышанные слова', () {
    test('собираются в реплики по предложениям, у каждого слова своё время', () {
      final cues = Heard.read('100\t300\t0\tHello,\n400\t800\t0\tworld.\nмусор\n900\t1200\t0\tBye\n');
      expect([for (final cue in cues) cue.text], ['Hello, world.', 'Bye']);
      expect(cues.first.wordStarts, const [Duration(milliseconds: 100), Duration(milliseconds: 400)]);
      expect(cues.first.end, const Duration(milliseconds: 800));
    });

    test('длинная речь без точек режется, слитное письмо не разрывается пробелами', () {
      final long = Heard.read([for (var at = 0; at < 60; at++) '${at * 100}\t${at * 100 + 90}\t0\tword'].join('\n'));
      expect(long.length, greaterThan(4));
      expect(long.every((cue) => cue.text.length < 60), isTrue);
      final chinese = Heard.read('0\t100\t0\t你\n100\t200\t1\t好。\n');
      expect((chinese.single.text, chinese.single.wordStarts), ('你好。', null));
    });
  });

  group('ролик без субтитров', () {
    late Directory folder;
    late PaperVoice voice;
    late PaperEars link;
    late Playback playback;
    late Transcripts transcripts;
    late Dub dub;
    late List<String> notices, asked;
    late int taken;
    Completer<void>? gate;
    final packed = gzip.encode(utf8.encode('слова'));

    setUp(() {
      folder = temporaryFolder();
      voice = PaperVoice();
      link = PaperEars();
      notices = [];
      asked = [];
      taken = 0;
      gate = null;
      final memory = SavedMap(File('${folder.path}/settings.json'));
      final settings = Settings(memory)..russianVoice = true;
      playback = Playback(
        player: FakePlayer(),
        settings: settings,
        resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async => sourceOf(id),
        saved: (_) => null,
        pageOf: (_) async => const WatchPage(),
        sponsorsOf: (_, _) async => const [],
        memory: memory,
      );
      final site = MockClient((request) async {
        if (!request.url.host.contains('githubusercontent')) return http.Response('', 404);
        asked.add(request.url.pathSegments.last);
        return http.Response.bytes(packed, 200);
      });
      transcripts = Transcripts(InnerTube(site), saved: (_) => null, folder: Directory('${folder.path}/transcripts'));
      final size = packed.length, file = (size, '$size', size, '$size');
      dub = Dub(
        playback,
        transcripts,
        settings,
        voice,
        VoicePack(Directory('${folder.path}/voice'), site, voice.hash, files: const []),
        onNotice: notices.add,
        interpreter: Interpreter(
          Directory('${folder.path}/interpreter'),
          site,
          voice,
          pause: Duration.zero,
          common: [('core.ttpack.gz', size, '$size')],
          languages: {'en': file, 'de': file, 'ru': file},
          writers: {'ru': (size, '$size')},
        ),
        ears: Ears(
          Directory('${folder.path}/ears'),
          site,
          link,
          voice.blob,
          (video, {required isCancelled, required onPart}) async {
            taken++;
            onPart(0.5);
            await gate?.future;
            return isCancelled() ? null : File('${folder.path}/${video.id}.m4a');
          },
          pause: Duration.zero,
          common: [('vad.gz', size, '$size')],
          models: {'en-es': (size, '$size'), 'fr-de': (size, '$size')},
        ),
      );
    });
    tearDown(() {
      dub.dispose();
      playback.dispose();
      folder.deleteSync(recursive: true);
    });

    Future<void> play(String id, bool Function() isDone) async {
      await playback.open(Video(id: id, title: 'Talk', channel: 'Coffee Lab'));
      playback.state.value = PlayerState(videoId: id, isPlaying: true);
      for (var wait = 0; wait < 250 && !isDone(); wait++) {
        await settle();
      }
      await settle();
    }

    test('слушает сам, переводит по ходу дела и запоминает', () async {
      await play('a', () => transcripts.languageOf('a') == 'ru');
      expect(link.asked, [('en-es', 'en')]);
      expect(asked, containsAll(['vad.gz', 'en-es.tzf.gz', 'core.ttpack.gz']));
      expect(voice.started.single.$3, hasLength(1), reason: 'голос начинает с первой же фразы');
      expect(voice.later, hasLength(1));
      expect(voice.added, {0: 'по-русски: Hello there.', 1: 'по-русски: Good bye.'});
      expect([for (final cue in await transcripts.of('a')) cue.text], voice.added.values);
      expect(notices.first, contains('распознавание речи'));
    });

    test('расслышанное лежит на диске: второй раз не слушает', () async {
      transcripts.keepHeard('b', 'en', Heard.read(link.pieces.first));
      final again = Transcripts(
        InnerTube(MockClient((_) async => http.Response('', 404))),
        saved: (_) => null,
        folder: Directory('${folder.path}/transcripts'),
      );
      expect((await again.of('b')).single.text, 'Hello there.');
      expect(again.languageOf('b'), 'en');
      await play('b', () => voice.added.isNotEmpty);
      expect(taken, 0);
      expect(voice.added, {0: 'по-русски: Hello there.'});
    });

    test('знак рассказывает, чего ждёт; ушли с ролика — всё бросает', () async {
      gate = Completer<void>();
      await play('a', () => dub.ears?.taken != null && dub.ears?.part == null);
      expect(dub.stage, DubStage.hearing);
      expect(DubNote.textOf(dub), 'Беру звук 50%');
      dub.turn(isOn: false);
      gate!.complete();
      await settle();
      expect((dub.stage, link.stops), (DubStage.idle, 1));
      expect(link.asked, isEmpty);
    });

    test('говорят по-русски: голос не нужен', () async {
      link.spoken = 'ru';
      await play('a', () => dub.stage == DubStage.native);
      expect(dub.stage, DubStage.native);
      expect(taken, 1);
      expect(voice.started, isEmpty);
    });

    test('без речи и с незнакомым языком звучит оригинал', () async {
      link.spoken = null;
      await play('a', () => dub.stage == DubStage.noText);
      expect(notices.last, contains('не слышно речи'));
      link.spoken = 'other';
      await play('b', () => notices.last.contains('не понимает'));
      expect(dub.stage, DubStage.noText);
      expect(voice.started, isEmpty);
    });

    test('сбой распознавания виден человеку, расслышанная часть всё же звучит', () async {
      link
        ..isWhole = false
        ..pieces = const [];
      await play('a', () => dub.stage == DubStage.noText);
      expect(dub.stage, DubStage.noText);
      link.pieces = ['0\t400\t0\tHello.\n'];
      await play('b', () => voice.added.isNotEmpty);
      expect(voice.added, {0: 'по-русски: Hello.'});
    });
  });
}
