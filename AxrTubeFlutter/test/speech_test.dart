import 'dart:io';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/dub/dub.dart';
import 'package:axrtube/dub/ears.dart';
import 'package:axrtube/dub/interpreter.dart';
import 'package:axrtube/dub/voice_pack.dart';
import 'package:axrtube/look/look.dart';
import 'package:axrtube/speech/speech_packs.dart';
import 'package:axrtube/speech/speech_screen.dart';
import 'package:axrtube/stress/stress.dart';
import 'package:axrtube/talk/talk_desk.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'crowd_test.dart' show PaperCrowd, paperCrowd;
import 'dub_test.dart' show PaperVoice;
import 'ears_test.dart' show PaperEars;
import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'shots.dart';

void main() {
  setUpAll(loadFonts);
  late Directory folder;
  late PaperVoice link;
  late bool isOnline;
  final asked = <String>[];

  setUp(() {
    folder = temporaryFolder();
    link = PaperVoice();
    isOnline = true;
    asked.clear();
  });
  tearDown(() => folder.deleteSync(recursive: true));

  http.Client net() => MockClient((request) async {
    asked.add(request.url.pathSegments.last);
    return isOnline ? http.Response('abc', 200) : http.Response('', 404);
  });
  Future<String?> hash(String path) async => 'ok';
  VoicePack voice() => VoicePack(Directory('${folder.path}/voice'), net(), hash, files: const [('v.onnx', 3, 'ok')]);
  Interpreter words() => Interpreter(Directory('${folder.path}/words'), net(), link, pause: Duration.zero);
  Ears ears() => Ears(
    Directory('${folder.path}/ears'),
    net(),
    PaperEars(),
    hash,
    (_, {required isCancelled, required onPart}) async => null,
    pause: Duration.zero,
  );
  Stress stress() => Stress(
    Directory('${folder.path}/stress'),
    net(),
    hash,
    files: const [('book.bin', 3, 'ok')],
    pause: Duration.zero,
  );
  void put(String name, [int size = 3]) => File('${folder.path}/$name')
    ..createSync(recursive: true)
    ..writeAsBytesSync(List.filled(size, 0));

  test('скачивает всё по очереди, считает место и удаляет по одной', () async {
    final packs = SpeechPacks(voice(), stress: stress());
    expect((packs.missing, packs.basic, packs.weight), (6, 6, 0));
    await packs.fetchAll();
    expect(asked, ['v.onnx', 'book.bin']);
    expect((packs.missing, packs.weight, packs.isFetchingAll), (0, 6, false));
    packs.delete(SpeechPart.stress);
    expect((packs.isReady(SpeechPart.voice), packs.isReady(SpeechPart.stress), packs.weight), (true, false, 3));
    packs.deleteAll();
    expect((packs.missing, packs.weight), (6, 0));
  });

  test('связи нет: говорит об этом у каждой, потом докачивает', () async {
    isOnline = false;
    final packs = SpeechPacks(voice(), stress: stress());
    await packs.fetchAll();
    expect([for (final part in packs.parts) packs.isFailed(part)], [true, true]);
    isOnline = true;
    await packs.fetch(SpeechPart.voice);
    expect([for (final part in packs.parts) packs.isFailed(part)], [false, true]);
  });

  test('языки и неподходящий телефон', () {
    put('words/core.ttpack');
    put('words/en.ttpack');
    put('words/ru.ttpack');
    put('ears/fr-de.tzf');
    final crowd = paperCrowd(folder, PaperCrowd())..isHere = false;
    final packs = SpeechPacks(voice(), interpreter: words(), ears: ears(), crowd: crowd);
    expect(packs.languagesOf(SpeechPart.interpreter), ['en', 'ru']);
    expect(packs.languagesOf(SpeechPart.ears), ['fr', 'de']);
    expect(packs.parts, isNot(contains(SpeechPart.crowd)));
  });

  testWidgets('экран: всё в одном месте', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1080, 4300);
    addTearDown(tester.view.reset);
    final services = Services(device: FakeDevice(folder), player: FakePlayer(), client: fakeTube, folder: folder);
    final interpreter = words(), hearing = ears(), marks = stress(), pack = voice();
    final crowd = paperCrowd(folder, PaperCrowd());
    services
      ..dub = Dub(
        services.playback,
        services.transcripts,
        services.settings,
        link,
        pack,
        interpreter: interpreter,
        ears: hearing,
        stress: marks,
        crowd: crowd,
        onNotice: (_) {},
      )
      ..talk = TalkDesk.open(
        Directory('${folder.path}/talk'),
        (ears: hearing, interpreter: interpreter, voice: pack, stress: marks, crowd: crowd),
        favourite: () => 5,
        guess: (_) async => 'en',
        onNotice: (_) {},
        onListen: () {},
      );
    Future<void> open(Look look) async {
      await tester.pumpWidget(
        Scope(
          key: UniqueKey(),
          services: services,
          child: MaterialApp(debugShowCheckedModeBanner: false, theme: look.theme, home: const SpeechScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open(Look.light);
    for (final title in ['Озвучивать по-русски', 'Различать людей', 'Я в наушниках', 'Голос', 'Ударения', 'Перевод']) {
      expect(find.text(title), findsWidgets, reason: title);
    }
    expect(find.textContaining('Скачать всё'), findsOneWidget);
    await shoot(tester, 'speech-empty');

    put('voice/v.onnx', 145000000);
    put('stress/book.bin', 21000000);
    put('crowd/model.gguf', 107000000);
    for (final name in ['core', 'en', 'en_in', 'ru', 'ru_out', 'fr', 'es', 'de', 'it']) {
      put('words/$name.ttpack', 6000000);
    }
    pack.isReady = true;
    await open(Look.matrix(greenCovers: true));
    expect(find.textContaining('занято'), findsOneWidget);
    await shoot(tester, 'speech');
    await tester.tap(find.text('Различать людей'));
    await tester.pumpAndSettle();
    expect((services.settings.manyVoices, services.talk!.talker.options.knowsPeople), (false, false));
    await tester.tap(find.text('Кто говорит'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить').last);
    await tester.pumpAndSettle();
    expect((crowd.isReady, marks.isReady), (false, true));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
