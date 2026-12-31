import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/dub/interpreter.dart';
import 'package:axrtube/dub/interpreter_files.dart';
import 'package:axrtube/dub/voice_pack.dart';
import 'package:axrtube/look/look.dart';
import 'package:axrtube/stress/stress.dart';
import 'package:axrtube/stress/stressed_dub.dart';
import 'package:axrtube/tale/music/mood.dart';
import 'package:axrtube/tale/music/music_loop.dart';
import 'package:axrtube/tale/music/music_mix.dart';
import 'package:axrtube/tale/tale_language.dart';
import 'package:axrtube/tale/tale_link.dart';
import 'package:axrtube/tale/tale_screen.dart';
import 'package:axrtube/tale/tale_shelf.dart';
import 'package:axrtube/tale/tale_studio.dart';
import 'package:axrtube/tale/tale_text.dart';
import 'package:axrtube/tale/word_clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'dub_test.dart' show PaperVoice;
import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'shots.dart';

/// Голос на бумаге: каждая буква длится 50 мс, пауз внутри фраз нет.
class PaperTale implements TaleLink {
  final said = <String>[], films = <TaleScript>[];
  late File sound;
  int _at = 0;
  bool isOpen = false;
  void Function(String text)? onSay;

  @override
  Future<String?> language(String text) async => null;
  @override
  Future<int?> open(String folder, int speaker, String sound) async {
    this.sound = File(sound)..writeAsBytesSync(const []);
    _at = 0;
    isOpen = true;
    return 16000;
  }

  @override
  Future<TaleSaid?> say(String text, {required String language, required double speed, required int pause}) async {
    onSay?.call(text);
    if (text.isNotEmpty) said.add(text);
    final length = text.length * 50, at = _at;
    _at += length + pause;
    sound.writeAsBytesSync(Uint8List((length + pause) * 32), mode: FileMode.append);
    return (at: at, length: length, gaps: const <(int, int)>[]);
  }

  @override
  Future<void> close() async => isOpen = false;
  @override
  Future<bool> film(TaleScript script, {required String sound, required int rate, required String out}) async {
    films.add(script);
    File(out).writeAsBytesSync([1, 2, 3]);
    return true;
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> watch(String path) async {}
  @override
  Future<void> keep(String path) async {}
  @override
  Future<void> share(String path) async {}
  @override
  set onPart(void Function(double part) listener) {}
}

void main() {
  setUpAll(loadFonts);
  late Directory folder;
  late PaperTale tale;
  late PaperVoice voice;
  late TaleStudio studio;
  final offline = MockClient((_) async => http.Response('', 404));

  setUp(() {
    folder = temporaryFolder();
    tale = PaperTale();
    voice = PaperVoice();
    final stress = Stress(Directory('${folder.path}/stress'), offline, voice.hash, pause: Duration.zero);
    final interpreter = Interpreter(Directory('${folder.path}/words'), offline, voice, pause: Duration.zero);
    for (final name in ['core', 'en', 'en_in', 'ru', 'ru_out', 'ja', 'ja_out']) {
      File('${folder.path}/words/$name.ttpack').createSync(recursive: true);
    }
    studio = TaleStudio(
      tale,
      VoicePack(Directory('${folder.path}/voice'), offline, voice.hash, files: const []),
      interpreter,
      stress,
      TaleShelf(Directory('${folder.path}/tales')),
      () async => 10000000000,
    );
  });
  tearDown(() {
    studio.dispose();
    folder.deleteSync(recursive: true);
  });

  group('текст', () {
    test('из субтитров уходят номера, время и повторы, ссылки и разметка не читаются', () {
      const srt =
          '1\n00:00:01,000 --> 00:00:02,000\nПривет, друзья\n\n2\n00:00:02,000 --> 00:00:03,000\nПривет, друзья\n\n'
          '3\n00:00:03,000 --> 00:00:04,000\nсегодня варим <i>кофе</i>.\n';
      expect(TaleText.paragraphs(srt), ['Привет, друзья сегодня варим кофе .']);
      expect(TaleText.paragraphs('# Заголовок\n\nСмотри https://ya.ru тут'), ['Заголовок', 'Смотри тут']);
      expect(TaleText.paragraphs('  \n 123'), ['123'], reason: 'одно число — это текст, а не субтитры');
    });

    test('длинное предложение режется, ни одно слово не теряется', () {
      final long = List.generate(90, (index) => 'слово$index').join(' ');
      final parts = TaleText.sentences('$long. Конец!');
      expect(parts.every((one) => one.length <= TaleText.longest), isTrue);
      expect(parts.join(' '), '$long. Конец!');
    });

    test('по-японски слова стоят вплотную', () {
      final words = TaleText.words('速い狐が走る。');
      expect(words.length, greaterThan(2));
      expect(words.first.isJoined, isFalse);
      expect(words.skip(1).every((word) => word.isJoined), isTrue);
    });
  });

  test('слово после запятой начинается там, где кончилась пауза', () {
    final words = TaleText.words('Привет, мир');
    final starts = WordClock.starts(words, 1500, [(600, 900)]);
    expect(starts, [0, 900]);
    expect(WordClock.starts(words, 1000, const []).last, inInclusiveRange(400, 800));
  });

  group('студия', () {
    test('русский текст: слова по порядку, абзацы отмечены, черновики убраны', () async {
      final film = await studio.film('Старая лодка плыла.\n\nНаступила ночь!', speaker: 5);
      expect(studio.problem, isNull);
      expect(TaleShelf.title(film!), 'Старая лодка плыла');
      final script = tale.films.single;
      expect(script.texts, ['Старая', 'лодка', 'плыла.', 'Наступила', 'ночь!']);
      expect(script.starts, [0, 3]);
      expect(script.times, [...script.times]..sort());
      expect(script.times.first, 350);
      expect(tale.isOpen, isFalse);
      expect(folder.listSync(recursive: true).where((one) => one.path.endsWith('.pcm')), isEmpty);
      expect(studio.shelf.all.single.path, film.path);
    });

    test('перевод: абзацы на месте, голос читает переведённое', () async {
      final text = await studio.translate('One two.\n\nThree four. Five.', 'ru');
      expect(text, 'по-русски: One two.\n\nпо-русски: Three four. по-русски: Five.');
      await studio.film('One two.', speaker: 5, target: 'ja');
      expect(tale.said.single, 'по-русски: One two.');
    });

    test('язык без голоса и пустой текст объясняются словами', () async {
      expect(await studio.film('One two.', speaker: 5, target: 'zh'), isNull);
      expect(studio.problem, isNotNull);
      expect(await studio.film(' \n ', speaker: 5), isNull);
      expect(studio.problem, 'Здесь нет текста');
    });

    test('остановили посреди чтения: видео нет, ошибки нет, голос отпущен', () async {
      tale.onSay = (text) {
        if (text.startsWith('Второе')) studio.stop();
      };
      expect(await studio.film('Первое. Второе. Третье.', speaker: 5), isNull);
      expect(studio.problem, isNull);
      expect(tale.said, hasLength(2));
      expect(tale.isOpen, isFalse);
      expect(studio.isBusy, isFalse);
    });
  });

  test('у каждого языка переводчика есть имя', () {
    expect({...taleLanguages.keys, ...silentLanguages.keys}, interpreterWriters.keys.toSet());
  });

  group('музыка', () {
    test('настроение узнаётся по словам, похожие слова не путают', () {
      expect(Mood.of('Шторм ломает мачты, ужасная опасность'), Mood.tense);
      expect(Mood.of('Он плакал от горя и тоски'), Mood.sad);
      expect(Mood.of('Тихая река и лес, спокойный отдых'), Mood.calm);
      expect(Mood.of('Реклама, лестница, кровать, стартовал вектор'), isNull);
    });

    test('меняется вместе с текстом, но не на каждой фразе', () {
      final turns = MoodPlan.of([
        (at: 350, text: 'Тихий спокойный вечер у реки.', endsParagraph: true),
        (at: 5000, text: 'Шторм!', endsParagraph: false),
        (at: 6000, text: 'Тихо, покой и отдых в лесу.', endsParagraph: true),
        (at: 12000, text: 'Внезапно раздался взрыв, паника и страх!', endsParagraph: true),
        (at: 60000, text: 'Обычная фраза.', endsParagraph: true),
      ]);
      expect(turns, [(at: 0, mood: Mood.calm), (at: 12000, mood: Mood.tense)]);
    });

    test('кусок повторяется без щелчка', () {
      for (final mood in Mood.values) {
        final loop = MusicLoop.make(mood);
        var step = 0.0;
        for (var at = 1; at < loop.length; at++) {
          step = max(step, (loop[at] - loop[at - 1]).abs());
        }
        expect((loop.first - loop.last).abs(), lessThanOrEqualTo(step), reason: '$mood');
        expect(loop.map((value) => value.abs()).reduce(max), lessThan(0.8), reason: '$mood');
      }
    });

    test('под речью тише, чем в паузе, длина прежняя', () {
      const rate = 16000;
      final voice = Int16List(rate * 12);
      for (var at = rate * 6; at < voice.length; at++) {
        voice[at] = at.isEven ? 6000 : -6000;
      }
      final file = File('${folder.path}/voice.pcm')..writeAsBytesSync(voice.buffer.asUint8List());
      MusicMix.lay(file, rate, [(at: 0, mood: Mood.calm)]);
      final mixed = Int16List.sublistView(file.readAsBytesSync());
      expect(mixed.length, voice.length);
      double music(int from, int to) {
        var sum = 0.0;
        for (var at = from * rate; at < to * rate; at += 2) {
          // Голос в пробе прыгает через отсчёт, и в сумме соседей от него ничего не остаётся.
          sum += pow((mixed[at] + mixed[at + 1]) / 2, 2);
        }
        return sqrt(sum / ((to - from) * rate / 2));
      }

      expect(music(2, 5), greaterThan(200));
      expect(music(7, 9), lessThan(music(2, 5) * 0.8));
    });
  });

  test('голос роликов получает ударения, а сменившийся ролик старых не получает', () async {
    final stress = Stress(
      Directory('${folder.path}/marks'),
      offline,
      voice.hash,
      pause: Duration.zero,
      files: const [],
    );
    addTearDown(stress.dispose);
    for (final name in ['book.bin', 'forks.txt.gz', 'mind.bin.gz']) {
      final bytes = File('voice/$name').readAsBytesSync(), isPacked = name.endsWith('.gz');
      File('${folder.path}/marks/${name.replaceFirst('.gz', '')}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(isPacked ? gzip.decode(bytes) : bytes);
    }
    final dub = StressedDub(voice, stress);
    const start = Duration.zero, end = Duration(seconds: 3);
    await dub.start('one', '', 5, [
      (start: start, end: end, text: 'Красивая лодка.'),
      (start: start, end: end, text: 'Он закрыл дверь на замок.'),
    ]);
    expect(voice.started.single.$3.map((one) => one.text), ['Краси́вая ло́дка.', 'Он закры́л дверь на замок.']);
    for (var wait = 0; wait < 200 && voice.added.isEmpty; wait++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(voice.added, {1: 'Он закры́л дверь на замо́к.'});
    final late = dub.add('one', {0: 'Поздно'});
    await dub.stop();
    await late;
    expect(voice.added.keys, [1]);
  });

  testWidgets('экран: пустой, с текстом и за работой', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1320, 2868);
    addTearDown(tester.view.reset);
    final services = Services(device: FakeDevice(folder), player: FakePlayer(), client: fakeTube, folder: folder)
      ..tale = studio;
    await tester.pumpWidget(
      Scope(
        services: services,
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: Look.dark.theme, home: const TaleScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Сделать видео'), findsOneWidget);
    await shoot(tester, 'tale-empty');
    await tester.enterText(find.byType(TextField), 'Старая лодка плыла по реке. Наступила ночь, и всё стихло.');
    await tester.pumpAndSettle();
    expect(find.text('Очистить'), findsOneWidget);
    await shoot(tester, 'tale');
  });
}
