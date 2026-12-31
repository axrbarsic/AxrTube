import 'dart:convert';
import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/dub/dub.dart';
import 'package:axrtube/dub/dub_link.dart';
import 'package:axrtube/dub/phrases.dart';
import 'package:axrtube/dub/voice_pack.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/player/receiver.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/transcript/transcripts.dart';
import 'package:axrtube/transcript/web_vtt.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:axrtube/youtube/player_info.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

class PaperVoice implements DubLink {
  final started = <(String, int, List<Phrase>)>[];
  int stops = 0;
  late void Function(DubNews news) say;

  @override
  Future<bool> start(String id, String folder, int speaker, List<Phrase> phrases) async {
    started.add((id, speaker, phrases));
    return true;
  }

  @override
  Future<void> stop() async => stops++;
  @override
  Future<String?> hash(String path) async => '${File(path).lengthSync()}';
  @override
  set onNews(void Function(DubNews news) listener) => say = listener;
}

Cue cue(int from, int to, String text) => Cue(
  start: Duration(milliseconds: from),
  end: Duration(milliseconds: to),
  text: text,
);

CaptionTrack track(String language, {bool isRecognized = true}) =>
    CaptionTrack(url: Uri.parse('https://t.test'), language: language, name: language, isRecognized: isRecognized);

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('фразы', () {
    test('обрывки реплик собираются в предложения, пометки не читаются', () {
      final phrases = Phrases.of([
        cue(0, 1000, '[Музыка]'),
        cue(1000, 2000, '>> Привет, сегодня'),
        cue(2000, 3500, 'мы варим кофе.'),
        cue(3500, 5000, 'Он вкусный ♪'),
        cue(9000, 9900, 'А это уже потом'),
      ]);
      expect(
        [for (final one in phrases) one.text],
        ['Привет, сегодня мы варим кофе.', 'Он вкусный', 'А это уже потом'],
      );
      expect(phrases[0].start, const Duration(seconds: 1));
      expect(phrases[0].end, const Duration(milliseconds: 3500), reason: 'до начала следующей');
      expect(phrases.last.end, const Duration(milliseconds: 12900));
    });

    test('без точек фраза всё равно не бесконечная, повторы не звучат дважды', () {
      final long = Phrases.of([
        for (var line = 0; line < 40; line++) cue(line * 1000, line * 1000 + 1000, 'слово$line и ещё слово'),
      ]);
      expect(long.length, greaterThan(3));
      expect(long.every((one) => one.text.length <= 170), isTrue);
      final echo = Phrases.of([cue(0, 1000, 'раз два три'), cue(1000, 2000, 'два три четыре')]);
      expect(echo.single.text, 'раз два три четыре');
    });
  });

  group('голос', () {
    late Directory folder;
    late PaperVoice voice;
    late Playback playback;
    late Settings settings;
    late Dub dub;
    late List<String> notices;
    late String words;
    late List<CaptionTrack> captions;

    PlayerState at(String id, {Receiver? receiver, List<SoundTrack> sounds = const []}) =>
        PlayerState(videoId: id, isPlaying: true, receiver: receiver, sounds: sounds);

    setUp(() {
      folder = temporaryFolder();
      voice = PaperVoice();
      notices = [];
      words = 'Это русский текст ролика.';
      captions = [track('en')];
      final memory = SavedMap(File('${folder.path}/settings.json')), player = FakePlayer();
      settings = Settings(memory);
      playback = Playback(
        player: player,
        settings: settings,
        resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async =>
            sourceOf(id, captions: captions),
        saved: (_) => null,
        pageOf: (_) async => const WatchPage(),
        sponsorsOf: (_, _) async => const [],
        memory: memory,
      );
      final nobody = MockClient((_) async => http.Response('', 404));
      final transcripts = Transcripts(InnerTube(nobody), saved: (_) => null)
        ..given = (id) async => [cue(0, 2000, words)];
      final pack = VoicePack(Directory('${folder.path}/voice'), nobody, voice.hash, files: const []);
      dub = Dub(playback, transcripts, settings, voice, pack, onNotice: notices.add);
    });
    tearDown(() {
      dub.dispose();
      playback.dispose();
      folder.deleteSync(recursive: true);
    });

    Future<void> play(String id, {Receiver? receiver}) async {
      await playback.open(video(id));
      playback.state.value = at(id, receiver: receiver);
      await settle();
    }

    test('выключенный молчит, включённый говорит, выключение слышно сразу', () async {
      await play('a');
      expect(voice.started, isEmpty);
      dub.turn(isOn: true);
      await settle();
      expect(voice.started.single.$1, 'a');
      expect(voice.started.single.$3.single.text, words);
      voice.say((id: 'a', supply: const Duration(seconds: 9), ratio: 2.5, error: null));
      expect(dub.stage, DubStage.speaking);
      final before = voice.stops;
      dub.turn(isOn: false);
      expect(voice.stops, before + 1);
      expect(dub.stage, DubStage.idle);
    });

    test('каждому ролику свой голос, положение ролика его не перезапускает', () async {
      settings.russianVoice = true;
      await play('a');
      for (var second = 0; second < 5; second++) {
        playback.state.value = PlayerState(
          videoId: 'a',
          isPlaying: true,
          position: Duration(seconds: second),
        );
      }
      await settle();
      expect(voice.started, hasLength(1));
      await play('b');
      expect([for (final one in voice.started) one.$1], ['a', 'b']);
      settings.voice = 2;
      await settle();
      expect(voice.started.last.$2, 2);
    });

    test('русский ролик не озвучивается: ни снятый по-русски, ни с русской дорожкой', () async {
      settings.russianVoice = true;
      captions = [track('ru')];
      await play('a');
      expect(voice.started, isEmpty);
      expect(dub.stage, DubStage.native);
      captions = [track('en'), track('ru', isRecognized: false)];
      await play('b');
      expect(voice.started.single.$1, 'b', reason: 'русские субтитры у английского ролика не помеха');
      const sounds = [
        (language: 'en', name: 'English', isOriginal: true, isSelected: false),
        (language: 'ru', name: 'Русский', isOriginal: false, isSelected: true),
      ];
      final before = voice.stops;
      playback.state.value = at('b', sounds: sounds);
      expect(voice.stops, before + 1);
      expect(dub.stage, DubStage.native);
    });

    test('нет русского текста: говорим об этом и не читаем чужой язык', () async {
      words = 'This is still English.';
      settings.russianVoice = true;
      await play('a');
      expect(voice.started, isEmpty);
      expect(dub.stage, DubStage.noText);
      expect(notices, hasLength(1));
    });

    test('на телевизоре голос телефона молчит', () async {
      settings.russianVoice = true;
      await play('a');
      playback.state.value = at('a', receiver: const Receiver(ReceiverStage.playing, 'ТВ', isApp: true));
      expect(dub.stage, DubStage.idle);
    });

    test('поломка голоса не трогает ролик', () async {
      settings.russianVoice = true;
      await play('a');
      voice.say((id: 'a', supply: Duration.zero, ratio: 0, error: 'нет файла'));
      expect(dub.stage, DubStage.failed);
      expect(notices, hasLength(1));
      expect(playback.problem, isNull);
    });
  });

  group('модель голоса', () {
    late Directory folder;
    setUp(() => folder = temporaryFolder());
    tearDown(() => folder.deleteSync(recursive: true));
    const files = [('one', 6, '6'), ('two', 4, '4')];
    Future<String?> hash(String path) async => '${File(path).lengthSync()}';

    test('докачивает с того же места и проверяет сумму', () async {
      File('${folder.path}/one.part').writeAsStringSync('abc');
      final ranges = <String?>[];
      final pack = VoicePack(
        folder,
        MockClient((request) async {
          ranges.add(request.headers['range']);
          return request.url.path.endsWith('one') ? http.Response('def', 206) : http.Response('1234', 200);
        }),
        hash,
        files: files,
      );
      expect(pack.isReady, isFalse);
      await pack.fetch();
      expect(ranges, ['bytes=3-', null]);
      expect(utf8.decode(File('${folder.path}/one').readAsBytesSync()), 'abcdef');
      expect((pack.isReady, pack.problem, pack.part), (true, null, null));
      pack.delete();
      expect((pack.isReady, folder.existsSync()), (false, false));
      folder.createSync();
    });

    test('испорченный файл не принимается, обрыв можно продолжить', () async {
      var answer = http.Response('123', 200);
      final pack = VoicePack(folder, MockClient((_) async => answer), hash, files: files);
      await pack.fetch();
      expect((pack.isReady, pack.problem != null), (false, true));
      expect(File('${folder.path}/one.part').existsSync(), isFalse);
      answer = http.Response('', 503);
      await pack.fetch();
      expect(pack.problem, 'Связь прервалась');
    });
  });
}
