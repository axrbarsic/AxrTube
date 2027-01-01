import 'dart:io';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/dub/ears.dart';
import 'package:axrtube/dub/interpreter.dart';
import 'package:axrtube/dub/voice_pack.dart';
import 'package:axrtube/dub/voices.dart';
import 'package:axrtube/look/look.dart';
import 'package:axrtube/stress/stress.dart';
import 'package:axrtube/talk/talk_desk.dart';
import 'package:axrtube/talk/talk_history_screen.dart';
import 'package:axrtube/talk/talk_link.dart';
import 'package:axrtube/talk/talk_options.dart';
import 'package:axrtube/talk/talk_options_screen.dart';
import 'package:axrtube/talk/talk_screen.dart';
import 'package:axrtube/talk/talker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'crowd_test.dart' show PaperCrowd, paperCrowd;
import 'dub_test.dart' show PaperVoice, settle;
import 'ears_test.dart' show PaperEars;
import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'shots.dart';

/// Микрофон на бумаге: слова ему диктует тест.
class PaperTalk implements TalkLink {
  final orders = <TalkOrder>[], said = <(String, String, int)>[], mutes = <bool>[], kept = <(int, int)>[];
  int stops = 0, rests = 0;
  late void Function(TalkNews news) tell;

  @override
  Future<void> start(TalkOrder order) async {
    orders.add(order);
    tell(TalkListening(knowsPeople: order.people.isNotEmpty));
  }

  @override
  Future<void> mute({required bool isMuted}) async => mutes.add(isMuted);
  @override
  Future<void> stop() async {
    stops++;
    tell(const TalkOver());
  }

  @override
  Future<bool> keep(int from, int to, String path) async {
    kept.add((from, to));
    return true;
  }

  @override
  Future<bool> say(String text, {required String language, required String folder, required int speaker}) async {
    said.add((text, language, speaker));
    return true;
  }

  @override
  Future<bool> play(String path) async => true;
  @override
  Future<void> hush() async {}
  @override
  Future<void> rest() async => rests++;
  @override
  set onNews(void Function(TalkNews news) listener) => tell = listener;

  void hear(String lines) => tell(TalkLines(lines));
}

void main() {
  setUpAll(loadFonts);
  late Directory folder;
  late PaperTalk link;
  late PaperVoice voice;
  late TalkDesk desk;
  late Talker talker;
  late List<String> notices;
  late int silenced;
  TalkOptions options() => talker.options;

  setUp(() {
    folder = temporaryFolder();
    link = PaperTalk();
    voice = PaperVoice()..interpret = (texts) => [for (final text in texts) 'пер. $text'];
    notices = [];
    silenced = 0;
    for (final name in ['core', 'en', 'en_in', 'en_out', 'ru', 'ru_in', 'ru_out']) {
      File('${folder.path}/words/$name.ttpack').createSync(recursive: true);
    }
    for (final name in ['silero_vad.onnx', 'tinylid.bin', 'en-es-it-pt.tzf', 'en-ru-uk.tzf']) {
      File('${folder.path}/ears/$name').createSync(recursive: true);
    }
    File('${folder.path}/crowd/model.gguf').createSync(recursive: true);
    final offline = MockClient((_) async => http.Response('', 404));
    desk = TalkDesk.open(
      Directory('${folder.path}/talk'),
      (
        ears: Ears(
          Directory('${folder.path}/ears'),
          offline,
          PaperEars(),
          voice.hash,
          (_, {required isCancelled, required onPart}) async => null,
          pause: Duration.zero,
        ),
        interpreter: Interpreter(Directory('${folder.path}/words'), offline, voice, pause: Duration.zero),
        voice: VoicePack(Directory('${folder.path}/voice'), offline, voice.hash, files: const []),
        stress: Stress(Directory('${folder.path}/stress'), offline, voice.hash, pause: Duration.zero),
        crowd: paperCrowd(folder, PaperCrowd()),
      ),
      favourite: () => 5,
      guess: (_) async => 'en',
      onNotice: notices.add,
      onListen: () => silenced++,
      link: link,
    );
    talker = desk.talker;
  });
  tearDown(() {
    talker.dispose();
    folder.deleteSync(recursive: true);
  });

  group('эфир', () {
    test('слушает, переводит и подписывает людей, ролик при этом молчит', () async {
      await talker.start();
      expect((talker.state, silenced), (TalkState.listening, 1));
      expect(link.orders.single.languages.keys.first, 'en');
      expect(link.orders.single.languages.keys, isNot(contains('uk')), reason: 'его легко спутать с русским');
      expect(link.orders.single.people, endsWith('model.gguf'));
      link.hear('draft\ten\t-1\thello the');
      expect(talker.draft?.text, 'hello the');
      link.hear('said\t1\ten\npart\t-1\t0\t900\thello there\ndraft\t\t-1\t\nend\n');
      await settle();
      expect(talker.draft, isNull);
      expect(talker.remarks.single.original, 'Hello there');
      expect(talker.remarks.single.translation, 'пер. Hello there');
      expect(link.said, isEmpty, reason: 'в эфире вслух читаем только по просьбе');
      link.hear('said\t1\ten\npart\t0\t0\t400\thello\npart\t1\t400\t900\tthere\nvoice\t0\t110\nvoice\t1\t210\n');
      await settle();
      expect(
        [for (final part in talker.remarks.single.parts) (part.who, part.translated)],
        [(0, 'пер. Hello'), (1, 'пер. There')],
      );
    });

    test('вслух: ждёт, пока договорят и станет ясно кто, и читает разными голосами', () async {
      options().isAloud = true;
      await talker.start();
      link.hear('draft\ten\t-1\thi\nsaid\t1\ten\npart\t-1\t0\t900\thi there\nvoice\t0\t110\nvoice\t1\t210\n');
      await settle();
      expect(link.said, isEmpty, reason: 'ещё говорят');
      link.hear('end\n');
      await settle();
      expect(link.said, isEmpty, reason: 'неизвестно, кто это');
      link.hear('said\t1\ten\npart\t0\t0\t400\thi\npart\t1\t400\t900\tthere\n');
      await settle();
      expect(
        [for (final (text, language, _) in link.said) (text, language)],
        [('пер. Hi', 'ru'), ('пер. There', 'ru')],
      );
      expect([for (final (_, _, speaker) in link.said) Voices.isWoman(speaker)], [false, true]);
      expect(link.mutes.first, isTrue, reason: 'сам себя не слушает');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(link.mutes.last, isFalse);
      link.hear('said\t1\ten\npart\t1\t0\t900\thi there\n');
      await settle();
      expect(link.said, hasLength(2), reason: 'уточнение второй раз не читаем');
    });

    test('сказанное по-русски не переводится', () async {
      await talker.start();
      link.hear('said\t1\tru\npart\t0\t0\t900\tпривет\nend\n');
      await settle();
      expect(talker.remarks.single.translation, 'Привет');
      expect(voice.languages, isEmpty);
    });

    test('микрофон не разрешили: объясняем и ничего не оставляем', () async {
      await talker.start();
      link.tell(const TalkDenied());
      expect(talker.isIdle, isTrue);
      expect(notices.single, contains('микрофона'));
      expect(talker.shelf.all, isEmpty);
    });
  });

  group('диалог', () {
    setUp(() => options().mode = TalkMode.pair);

    test('каждый язык переводится на другой и сразу звучит', () async {
      options().knowsPeople = false;
      await talker.start();
      expect(link.orders.single.languages.keys, ['ru', 'en']);
      expect(link.orders.single.people, '');
      link.hear('said\t1\tru\npart\t-1\t0\t900\tпривет\nend\n');
      await settle();
      link.hear('said\t2\ten\npart\t-1\t900\t1900\thello\nend\n');
      await settle();
      expect(
        [for (final (text, language, _) in link.said) (text, language)],
        [('пер. Привет', 'en'), ('пер. Hello', 'ru')],
      );
    });

    test('кнопка своего языка: угадывать нечего', () async {
      await talker.start(only: 'en');
      expect(link.orders.single.languages.keys, ['en']);
    });
  });

  test('история: живой голос, разговор целиком и удаление', () async {
    options().keepsSound = true;
    await talker.start();
    link.hear('said\t1\ten\npart\t0\t100\t900\thello\nend\n');
    await settle();
    talker.stop();
    expect(talker.isIdle, isTrue);
    expect(link.kept, [(100, 900)]);
    final tale = talker.shelf.all.single;
    expect((tale.mode, tale.remarks.single.record), (TalkMode.live, '1.wav'));
    expect(tale.text, 'Голос 1: Hello\nпер. Hello');
    talker.shelf.remove(tale);
    expect(talker.shelf.all, isEmpty);
  });

  test('текст: строки на местах, обратный перевод угадывается', () async {
    options().mode = TalkMode.text;
    expect(await desk.text.translate('One. Two.\n\nThree'), ('пер. One. пер. Two.\n\nпер. Three', 'ru'));
    options().to = 'en';
    expect((await desk.text.translate('One.'))?.$2, 'ru');
    expect(talker.shelf.all, isNotEmpty);
  });

  test('диктовка отдаёт слова и ничего не переводит', () async {
    final words = <String>[];
    await talker.start(only: 'ru', dictation: words.add);
    link.hear('said\t1\tru\npart\t-1\t0\t900\tкупить хлеб\n');
    link.hear('said\t1\tru\npart\t0\t0\t900\tкупить хлеб\nend\n');
    await settle();
    expect(words, ['Купить хлеб']);
    expect([...talker.remarks, ...voice.languages], isEmpty);
  });

  test('язык не скачать: не начинает и говорит почему', () async {
    options().from = 'de';
    await talker.start();
    expect(talker.isIdle, isTrue);
    expect(link.orders, isEmpty);
    expect(notices, isNotEmpty);
  });

  testWidgets('экраны: пусто, разговор, текст, настройки и история', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    final services = Services(device: FakeDevice(folder), player: FakePlayer(), client: fakeTube, folder: folder)
      ..talk = desk;
    Future<void> open(Widget screen, [Look look = Look.dark]) async {
      await tester.pumpWidget(
        Scope(
          key: UniqueKey(),
          services: services,
          child: MaterialApp(debugShowCheckedModeBanner: false, theme: look.theme, home: screen),
        ),
      );
      await tester.pumpAndSettle();
    }

    options().knowsPeople = true;
    await open(const TalkScreen());
    expect(find.text('Нажмите и говорите'), findsOneWidget);
    await shoot(tester, 'talk-empty');
    await tester.runAsync(talker.start);
    await tester.runAsync(() async {
      link
        ..hear('said\t1\ten\npart\t0\t0\t900\tgood evening everyone\nvoice\t0\t110\nend\n')
        ..hear('said\t2\ten\npart\t1\t900\t1900\tthank you for having me\nvoice\t1\t210\nend\n')
        ..hear('draft\ten\t0\tso let us start with')
        ..tell(const TalkLevel(0.6, 0));
      await settle();
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Голос 1'), findsNWidgets(2));
    expect(find.text('Слушаю, различаю голоса'), findsOneWidget);
    await shoot(tester, 'talk');
    await tester.tap(find.bySemanticsLabel('Остановить'));
    await tester.pumpAndSettle();
    await open(const TalkHistoryScreen(), Look.light);
    expect(find.text('Очистить историю'), findsOneWidget);
    await shoot(tester, 'talk-history');
    await open(const TalkOptionsScreen(), Look.matrix(greenCovers: true));
    await shoot(tester, 'talk-options');
    options().mode = TalkMode.pair;
    await open(const TalkScreen(), Look.light);
    await shoot(tester, 'talk-pair');
    await tester.tap(find.text('Текст'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Hello.');
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Перевести'));
      await settle();
    });
    await tester.pumpAndSettle();
    expect(find.text('пер. Hello.'), findsOneWidget);
    await shoot(tester, 'talk-text');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
