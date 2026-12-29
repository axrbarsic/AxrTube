import 'dart:io';
import 'dart:typed_data';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/look/look.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/transcript/living_words.dart';
import 'package:axrtube/transcript/spoken_list.dart';
import 'package:axrtube/transcript/spoken_view.dart';
import 'package:axrtube/transcript/transcript_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_tube.dart';
import 'fakes.dart';

const _channel = MethodChannel('axrtube/effects');

void main() {
  late Directory folder;
  late FakePlayer player;
  late Services services;
  late List<MethodCall> calls;
  var toggles = 0;

  setUp(() {
    folder = temporaryFolder();
    player = FakePlayer();
    services = Services(device: FakeDevice(folder), player: player, client: fakeTube, folder: folder);
    calls = [];
    toggles = 0;
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> settle(WidgetTester tester) async {
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(WidgetTester tester, {bool isStage = false, bool isCovered = false, bool isStill = false}) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return call.method == 'create' ? 7 : null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [Look.dark]),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: isStill),
          child: Scope(
            services: services,
            child: SpokenView(onToggle: () => toggles++, isStage: isStage, isCovered: isCovered),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  PlayerState at(int second, {bool isPlaying = true}) => PlayerState(
    videoId: 'video000001',
    isPlaying: isPlaying,
    position: Duration(seconds: second),
    duration: const Duration(minutes: 10),
  );

  Future<void> play(WidgetTester tester) async {
    await services.playback.open(video('video000001'));
    player.say(at(5));
    await settle(tester);
  }

  Map<Object?, Object?> told(String name) => calls
      .where((call) => call.method == 'tell')
      .map((call) => (call.arguments as Map)['news'] as Map<Object?, Object?>)
      .lastWhere((news) => news.containsKey(name));

  Future<void> news(WidgetTester tester, String method, Map<String, Object> values) async {
    final message = const StandardMethodCodec().encodeMethodCall(MethodCall(method, {'id': 7, ...values}));
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(_channel.name, message, (_) {});
    await tester.pump();
  }

  testWidgets('живая стенограмма получает слова, время каждого и место кнопок', (tester) async {
    await show(tester);
    await play(tester);
    expect((calls.first.arguments as Map)['kind'], 'sheet');
    final phrase = (told('phrases')['phrases']! as List).first as Map;
    expect((phrase['words'] as List).length, (phrase['starts'] as Float64List).length);
    expect(told('corner')['corner'], [74, 38]);
  });

  testWidgets('кнопка перебирает все виды и доходит до спокойного, на весь экран полотно крупнее', (tester) async {
    await show(tester, isStage: true);
    await play(tester);
    final kinds = <Object?>[];
    for (var turn = 0; turn < 3; turn++) {
      kinds.add((calls.lastWhere((call) => call.method == 'create').arguments as Map)['kind']);
      await tester.tap(find.bySemanticsLabel(RegExp('^Вид стенограммы')));
      await settle(tester);
    }
    expect(kinds, ['sheetStage', 'sea', 'wall']);
    expect(services.settings.transcriptStyle, TranscriptStyle.calm);
    expect(find.byType(LivingWords), findsNothing);
    // Из спокойного вида та же кнопка возвращает к первому.
    await tester.tap(find.bySemanticsLabel(RegExp('^Вид стенограммы')));
    await settle(tester);
    expect(services.settings.transcriptStyle, TranscriptStyle.sheet);
    expect(find.byType(LivingWords), findsOneWidget);
  });

  testWidgets('«Полёт» стоит в круге видов сразу за «Желе» и рисуется своим эффектом', (tester) async {
    TranscriptStyle.hasFlight = true;
    addTearDown(() => TranscriptStyle.hasFlight = false);
    await show(tester);
    await play(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Вид стенограммы')));
    await settle(tester);
    expect(services.settings.transcriptStyle, TranscriptStyle.flight);
    final kinds = [for (final call in calls.where((call) => call.method == 'create')) (call.arguments as Map)['kind']];
    expect(kinds, contains('flight'));
    expect(told('phrases')['phrases'], isNotEmpty);
  });

  testWidgets('выбранный «Полёт» там, где его нет, показывает «Желе»', (tester) async {
    services.settings.transcriptStyle = TranscriptStyle.flight;
    await show(tester);
    await play(tester);
    expect((calls.first.arguments as Map)['kind'], 'sheet');
  });

  group('код вместо текста', () {
    setUp(() => TranscriptStyle.hasCode = true);
    tearDown(() => TranscriptStyle.hasCode = false);

    testWidgets('бежит по выбору и текста у YouTube не просит', (tester) async {
      services.settings.transcriptStyle = TranscriptStyle.code;
      await show(tester);
      await play(tester);
      expect((calls.first.arguments as Map)['kind'], 'code');
      expect(services.transcripts.languageOf('video000001'), isNull);
      // Вернули стенограмму: тогда текст и понадобился.
      for (final style in [TranscriptStyle.calm, TranscriptStyle.sheet]) {
        await tester.tap(find.bySemanticsLabel(RegExp('^Вид стенограммы')));
        await settle(tester);
        expect(services.settings.transcriptStyle, style);
      }
      expect(told('phrases')['phrases'], isNotEmpty);
    });

    testWidgets('занимает место текста, которого нет, и говорит почему', (tester) async {
      final silent = MockClient((request) async {
        if (request.url.path == '/captions') return http.Response('', 429);
        final copy = http.Request(request.method, request.url)
          ..headers.addAll(request.headers)
          ..bodyBytes = request.bodyBytes;
        return http.Response.fromStream(await fakeTube.send(copy));
      });
      services = Services(device: FakeDevice(folder), player: player, client: silent, folder: folder);
      await show(tester);
      await play(tester);
      expect((calls.lastWhere((call) => call.method == 'create').arguments as Map)['kind'], 'code');
      expect(find.textContaining('YouTube временно не отдаёт текст'), findsOneWidget);
      // Код не пошёл: остаётся сообщение, а не пустое место.
      await news(tester, 'failed', {});
      await settle(tester);
      expect(find.byType(LivingWords), findsNothing);
      expect(find.textContaining('YouTube временно не отдаёт текст'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('короткое касание перематывает, долгое только тянет', (tester) async {
    await show(tester);
    await play(tester);
    final finger = await tester.startGesture(const Offset(200, 300));
    await finger.up(timeStamp: const Duration(milliseconds: 100));
    expect(told('release')['tap'], [200, 300]);
    final slow = await tester.startGesture(const Offset(200, 300));
    await slow.moveBy(const Offset(60, 0), timeStamp: const Duration(milliseconds: 100));
    expect(told('touch')['touch'], [260, 300]);
    await slow.up(timeStamp: const Duration(milliseconds: 200));
    expect(told('release').containsKey('tap'), isFalse);
    await news(tester, 'jump', {'seconds': 12.5});
    expect(player.seeks, [const Duration(milliseconds: 12500)]);
  });

  testWidgets('развели пальцы — раскрылась, и только один раз за жест', (tester) async {
    await show(tester);
    await play(tester);
    final one = await tester.startGesture(const Offset(300, 300), pointer: 1);
    final two = await tester.startGesture(const Offset(400, 300), pointer: 2);
    await two.moveBy(const Offset(-40, 0));
    expect(toggles, 0, reason: 'полоса от сведения не сворачивается');
    await two.up();
    final again = await tester.startGesture(const Offset(400, 300), pointer: 3);
    await again.moveBy(const Offset(60, 0));
    await again.moveBy(const Offset(60, 0));
    expect(toggles, 1);
    await again.up();
    await one.up();
    expect(told('release').containsKey('tap'), isFalse);
  });

  testWidgets('под раскрытой сценой полоса не рисует, а на паузе просыпается от перемотки', (tester) async {
    await show(tester);
    await play(tester);
    await show(tester, isCovered: true);
    expect((calls.lastWhere((call) => call.method == 'show').arguments as Map)['isVisible'], false);
    player.say(at(5, isPlaying: false));
    final before = calls.length;
    player.say(at(90, isPlaying: false));
    expect(calls.skip(before).where((call) => call.method == 'tell'), hasLength(1));
  });

  testWidgets('отказ видеочипа и «Уменьшение движения» оставляют спокойный список', (tester) async {
    await show(tester);
    await play(tester);
    expect(find.byType(LivingWords), findsOneWidget);
    await news(tester, 'failed', {});
    expect((find.byType(LivingWords).evaluate().length, find.byType(SpokenList).evaluate().length), (0, 1));
    await tester.pumpWidget(const SizedBox());
    await show(tester, isStill: true);
    expect(find.byType(SpokenList), findsOneWidget);
  });
}
