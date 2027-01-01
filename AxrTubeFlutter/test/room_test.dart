import 'dart:io';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/axr/axr_tab.dart';
import 'package:axrtube/dub/dub.dart';
import 'package:axrtube/dub/voice_pack.dart';
import 'package:axrtube/look/look.dart';
import 'package:axrtube/sight/room_screen.dart';
import 'package:axrtube/sight/sight_pack.dart';
import 'package:axrtube/speech/speech_packs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'dub_test.dart' show PaperVoice;
import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'shots.dart';

const _channel = MethodChannel('axrtube/effects');

void main() {
  setUpAll(loadFonts);
  late Directory folder;
  late VoicePack sight;
  late bool isOnline;
  final calls = <MethodCall>[];

  setUp(() {
    folder = temporaryFolder();
    isOnline = true;
    calls.clear();
    sight = VoicePack(
      Directory('${folder.path}/sight'),
      MockClient((_) async => isOnline ? http.Response('abc', 200) : http.Response('', 404)),
      (_) async => 'ok',
      files: const [('m.mlpackage/Data/w.bin', 3, 'ok')],
    );
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Services services(WidgetTester tester, {bool hasSight = true}) {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1320, 2868);
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return call.method == 'create' ? 7 : null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));
    final made = Services(device: FakeDevice(folder), player: FakePlayer(), client: fakeTube, folder: folder);
    final voice = VoicePack(Directory('${folder.path}/voice'), fakeTube, (_) async => 'ok');
    return made
      ..dub = Dub(
        made.playback,
        made.transcripts,
        made.settings,
        PaperVoice(),
        voice,
        sight: hasSight ? sight : null,
        onNotice: (_) {},
      );
  }

  Future<void> open(WidgetTester tester, Services services, Widget screen) async {
    await tester.pumpWidget(
      Scope(
        services: services,
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: Look.dark.theme, home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> say(WidgetTester tester, String state) async {
    final message = const StandardMethodCodec().encodeMethodCall(MethodCall('room', {'id': 7, 'state': state}));
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(_channel.name, message, (_) {});
    await tester.pumpAndSettle();
  }

  Map<Object?, Object?> told() =>
      (calls.lastWhere((call) => call.method == 'tell').arguments as Map<Object?, Object?>)['news']!
          as Map<Object?, Object?>;

  test('нейросеть кладётся папками, а без неё модели нет', () async {
    final folder_ = Directory('${folder.path}/real');
    expect(sightModel(sightPack(folder_, fakeTube, (_) async => 'ok')), isNull);
    await sight.fetch();
    expect(File('${sight.path}/m.mlpackage/Data/w.bin').existsSync(), isTrue);
    expect(sightModel(sight), startsWith(sight.path));
  });

  test('голосу и переводу глубина не нужна', () async {
    final voice = VoicePack(Directory('${folder.path}/v'), fakeTube, (_) async => 'ok', files: const [('v', 5, 'ok')]);
    final packs = SpeechPacks(voice, sight: sight);
    expect((packs.basic, packs.missing, packs.parts.last), (5, 8, SpeechPart.sight));
    isOnline = false;
    expect((await packs.fetch(SpeechPart.sight), packs.isFailed(SpeechPart.sight)), (false, true));
    isOnline = true;
    expect((await packs.fetch(SpeechPart.sight), packs.isReady(SpeechPart.sight)), (true, true));
    packs.delete(SpeechPart.sight);
    expect(packs.isReady(SpeechPart.sight), isFalse);
  });

  testWidgets('камера видна сразу, объём качается по кнопке и сообщается эффекту', (tester) async {
    await open(tester, services(tester), const RoomScreen());
    expect(calls.first.arguments, containsPair('kind', 'room'));
    expect(told(), {'model': null, 'isFront': false});
    expect(find.text('Скачать объём, 1 МБ'), findsOneWidget);
    await shoot(tester, 'room');
    await tester.runAsync(() async {
      await tester.tap(find.text('Скачать объём, 1 МБ'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(told()['model'], startsWith(sight.path));
    await say(tester, 'preparing');
    expect(find.textContaining('Готовлю объём'), findsOneWidget);
    await say(tester, 'ready');
    expect(find.textContaining('объём'), findsNothing);
    await tester.tap(find.byTooltip('Другая камера'));
    await tester.pumpAndSettle();
    expect(told()['isFront'], isTrue);
  });

  testWidgets('без доступа к камере ведёт в настройки', (tester) async {
    await open(tester, services(tester), const RoomScreen());
    await say(tester, 'denied');
    expect(find.text('Разрешить в настройках'), findsOneWidget);
  });

  testWidgets('плитка есть только там, где есть камера и нейросеть', (tester) async {
    await open(tester, services(tester), const Scaffold(body: AxrTab()));
    await tester.tap(find.text('Матрица'));
    await tester.pumpAndSettle();
    expect(find.byType(RoomScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();
    expect(find.byType(RoomScreen), findsNothing);
    expect(calls.last.method, 'dispose');
    await open(tester, services(tester, hasSight: false), Scaffold(key: UniqueKey(), body: const AxrTab()));
    expect(find.text('Матрица'), findsNothing);
  });
}
