import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/dub/dub.dart';
import 'package:axrtube/dub/dub_link.dart';
import 'package:axrtube/dub/dub_note.dart';
import 'package:axrtube/dub/interpreter.dart';
import 'package:axrtube/dub/live_translation.dart';
import 'package:axrtube/dub/phrases.dart';
import 'package:axrtube/dub/voice_pack.dart';
import 'package:axrtube/dub/voice_piece.dart';
import 'package:axrtube/feed/video.dart';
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
  Future<bool> start(String id, String folder, int speaker, List<Phrase> phrases, {bool isAway = false}) async {
    started.add((id, speaker, phrases));
    away.add(isAway);
    return true;
  }

  final away = <bool>[], places = <Duration>[];
  late void Function(String id, VoicePiece piece) hand;

  @override
  Future<void> hold({required bool isNeeded}) async {}
  @override
  Future<void> place(String id, Duration position, {required bool isPlaying}) async => places.add(position);
  @override
  set onPiece(void Function(String id, VoicePiece piece) listener) => hand = listener;

  @override
  Future<void> stop() async => stops++;
  final added = <int, String>{}, later = <Phrase>[];
  final languages = <String>[];
  List<String>? Function(List<String> texts) interpret = (texts) => [for (final text in texts) 'по-русски: $text'];

  @override
  Future<void> more(String id, List<Phrase> phrases) async => later.addAll(phrases);

  @override
  Future<void> add(String id, Map<int, String> texts) async => added.addAll(texts);
  @override
  Future<List<String>?> translate(String folder, String language, String target, List<String> texts) async {
    languages.add(language);
    return interpret(texts);
  }

  @override
  Future<void> rest() async {}
  @override
  Future<String?> blob(String path) => hash(path);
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
      voice.say((id: 'a', supply: const Duration(seconds: 9), ratio: 2.5, talks: true, plan: const {}, error: null));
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

    test('по AirPlay и на прежней версии телевизора голос молчит', () async {
      settings.russianVoice = true;
      await play('a');
      playback.state.value = at('a', receiver: const Receiver(ReceiverStage.playing, 'ТВ', isApp: true));
      expect(dub.stage, DubStage.idle);
    });

    test('поломка голоса не трогает ролик', () async {
      settings.russianVoice = true;
      await play('a');
      voice.say((id: 'a', supply: Duration.zero, ratio: 0, talks: true, plan: const {}, error: 'нет файла'));
      expect(dub.stage, DubStage.failed);
      expect(notices, hasLength(1));
      expect(playback.problem, isNull);
    });
  });

  group('переводчик на телефоне', () {
    late Directory folder;
    late PaperVoice voice;
    late Playback playback;
    late Transcripts transcripts;
    late Dub dub;
    late List<String> notices, asked;
    late int breaks;
    Completer<void>? gate;
    late List<CaptionTrack> captions;
    final packed = gzip.encode(utf8.encode('слова'));

    setUp(() {
      folder = temporaryFolder();
      voice = PaperVoice();
      notices = [];
      asked = [];
      breaks = 0;
      gate = null;
      captions = [track('en')];
      final memory = SavedMap(File('${folder.path}/settings.json'));
      final settings = Settings(memory)..russianVoice = true;
      playback = Playback(
        player: FakePlayer(),
        settings: settings,
        resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async =>
            sourceOf(id, captions: captions),
        saved: (_) => null,
        pageOf: (_) async => const WatchPage(),
        sponsorsOf: (_, _) async => const [],
        memory: memory,
      );
      final site = MockClient((request) async {
        await gate?.future;
        if (breaks-- > 0) throw http.ClientException('обрыв');
        asked.add(request.url.pathSegments.last);
        return http.Response.bytes(packed, 200);
      });
      transcripts = Transcripts(InnerTube(site), saved: (_) => null)
        ..given = (id) async => [cue(0, 2000, 'Hello there.'), cue(2000, 4000, 'This is English.')];
      final size = packed.length, file = (size, '$size', size, '$size');
      final interpreter = Interpreter(
        Directory('${folder.path}/interpreter'),
        site,
        voice,
        pause: Duration.zero,
        common: [('core.ttpack.gz', size, '$size')],
        languages: {'en': file, 'he': file, 'ru': file},
        writers: {'ru': (size, '$size')},
      );
      final pack = VoicePack(Directory('${folder.path}/voice'), site, voice.hash, files: const []);
      dub = Dub(playback, transcripts, settings, voice, pack, onNotice: notices.add, interpreter: interpreter);
    });
    tearDown(() {
      dub.dispose();
      playback.dispose();
      folder.deleteSync(recursive: true);
    });

    /// Ждёт, пока перевод дойдёт до конца или сорвётся: на занятом компьютере это дольше.
    Future<void> finished() async {
      for (var wait = 0; wait < 250 && voice.added.length < 2 && dub.stage != DubStage.noText; wait++) {
        await settle();
      }
      await settle();
    }

    Future<void> play(String id) async {
      await playback.open(video(id));
      playback.state.value = PlayerState(videoId: id, isPlaying: true);
      await finished();
    }

    test('английский ролик: докачал, перевёл, отдал голосу и запомнил', () async {
      await play('a');
      expect(asked, ['core.ttpack.gz', 'ru.ttpack.gz', 'ru_out.ttpack.gz', 'en.ttpack.gz', 'en_in.ttpack.gz']);
      expect(File('${folder.path}/interpreter/core.ttpack').readAsStringSync(), 'слова');
      expect(notices.single, contains('Докачиваю переводчик'));
      expect([for (final one in voice.started.single.$3) one.text], ['', '']);
      expect(voice.added, {0: 'по-русски: Hello there.', 1: 'по-русски: This is English.'});
      expect(voice.languages.toSet(), {'en'});
      await play('b');
      expect(asked, hasLength(5), reason: 'второй раз не качает');
    });

    test('перевод названия и пустой список дорожек за русский ролик не принимаются', () async {
      captions = const [];
      await playback.open(const Video(id: 'c', title: 'Как варить кофе', channel: 'Coffee Lab'));
      playback.state.value = const PlayerState(videoId: 'c', isPlaying: true);
      await finished();
      expect(voice.started.single.$1, 'c');
    });

    test('знак светится, только пока голос звучит', () async {
      await play('a');
      voice.say((id: 'a', supply: const Duration(seconds: 9), ratio: 6.0, talks: true, plan: const {}, error: null));
      await settle();
      expect((dub.talks.value, DubNote.textOf(dub)), (true, 'По-русски'));
      voice.say((id: 'a', supply: const Duration(seconds: 9), ratio: 6.0, talks: false, plan: const {}, error: null));
      await settle();
      expect(dub.talks.value, isFalse);
      dub.turn(isOn: false);
      await settle();
      expect(DubNote.textOf(dub), isNull);
    });

    test('стенограмма идёт по расписанию голоса, замолчал — обычная', () async {
      await play('a');
      expect(dub.words.value?.id, 'a');
      final slot = (start: const Duration(seconds: 2), end: const Duration(seconds: 4));
      voice.say((id: 'a', supply: Duration.zero, ratio: 6.0, talks: true, plan: {0: slot}, error: null));
      expect(dub.words.value!.cues.first.start, slot.start);
      dub.turn(isOn: false);
      await settle();
      expect(dub.words.value, isNull);
    });

    test('обрыв докачки не мешает: продолжает сам', () async {
      breaks = 2;
      await play('a');
      expect(voice.added, hasLength(2));
      expect(notices.where((one) => one.contains('не скачался')), isEmpty);
    });

    test('переводчик качается заранее, но только на безлимитной сети', () async {
      await dub.look(isUnmetered: () async => false);
      expect(asked, isEmpty);
      await dub.look(isUnmetered: () async => true);
      expect(dub.interpreter!.isReady('en'), isTrue);
    });

    test('система перевела раньше, чем скачался переводчик: голос не ждёт', () async {
      gate = Completer<void>();
      await playback.open(video('a'));
      playback.state.value = const PlayerState(videoId: 'a', isPlaying: true);
      await settle();
      expect(dub.stage, DubStage.fetching);
      expect(DubNote.textOf(dub), contains('Качаю переводчик'));
      transcripts
        ..given = ((_) async => [cue(0, 2000, 'Перевод системы готов.')])
        ..renew('a');
      await settle();
      expect(voice.started.single.$3.single.text, 'Перевод системы готов.');
      gate!.complete();
      await settle();
      expect(voice.started, hasLength(1));
    });

    test('переводчик сломался: звучит оригинал, и об этом сказано', () async {
      voice.interpret = (_) => null;
      await play('a');
      expect(dub.stage, DubStage.noText);
      expect(notices.last, contains('Не вышло перевести'));
    });

    test('языки названы так, как их зовёт YouTube', () {
      expect(dub.interpreter!.known('en-US'), 'en');
      expect(dub.interpreter!.known('iw'), 'he');
      expect(dub.interpreter!.known('ru'), 'ru');
    });

    test('переводит то, что скоро прозвучит, после перемотки начинает оттуда', () async {
      var place = const Duration(minutes: 30);
      final given = <int>[];
      final translation = LiveTranslation(
        [
          for (var minute = 0; minute < 60; minute++)
            (start: Duration(minutes: minute), end: Duration(minutes: minute + 1), text: 'one'),
        ],
        translate: (texts) async => texts,
        place: () => place,
        give: (fresh) => given.addAll(fresh.keys),
      );
      final work = translation.run();
      await settle();
      expect(given, [30, 31, 32, 33, 34]);
      place = const Duration(minutes: 3);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(given.skip(5), [3, 4, 5, 6, 7]);
      translation.stop();
      expect(await work, isNull);
    });

    test('в фоне переводит не дальше, чем нужно голосу', () async {
      var reach = const Duration(seconds: 90);
      final given = <int>[];
      final translation = LiveTranslation(
        [
          for (var minute = 0; minute < 60; minute++)
            (start: Duration(minutes: minute), end: Duration(minutes: minute + 1), text: 'one'),
        ],
        translate: (texts) async => texts,
        place: () => Duration.zero,
        reach: () => reach,
        give: (fresh) => given.addAll(fresh.keys),
      );
      final work = translation.run();
      await settle();
      expect(given, [0, 1]);
      reach = const Duration(minutes: 3);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(given, [0, 1, 2]);
      translation.stop();
      expect(await work, isNull);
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
