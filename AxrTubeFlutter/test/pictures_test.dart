import 'dart:io';
import 'dart:ui' as ui;

import 'package:axrtube/app/services.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/feed/video_card.dart';
import 'package:axrtube/look/look.dart';
import 'package:axrtube/look/pictures.dart';
import 'package:axrtube/sense/screen_sense.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

void main() {
  late Directory folder;
  late List<int> png;
  var isOnline = true;
  final asked = <String>[];

  final client = MockClient((request) async {
    if (!request.url.host.contains('ytimg')) return http.Response('', 404);
    asked.add(request.url.pathSegments.last);
    if (!isOnline) throw const SocketException('Failed host lookup');
    return http.Response.bytes(png, 200);
  });

  setUp(() {
    folder = Directory.systemTemp.createTempSync();
    asked.clear();
    isOnline = true;
    PaintingBinding.instance.imageCache.clear();
  });
  tearDown(() => folder.deleteSync(recursive: true));

  final links = [
    for (final name in ['mqdefault', 'hqdefault']) Uri.parse('https://i.ytimg.com/vi/a/$name.jpg'),
  ];

  Future<void> start(WidgetTester tester, {Widget? screen, bool isCombat = false}) async {
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 32, 18), Paint()..color = Colors.red);
      final image = await recorder.endRecording().toImage(32, 18);
      png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    });
    final services = Services(device: FakeDevice(folder), player: FakePlayer(), client: client, folder: folder);
    services.settings.combatMode = isCombat;
    await tester.pumpWidget(
      MaterialApp(
        theme: Look.choose(services.settings, Brightness.dark).theme,
        home: Scope(
          services: services,
          child: Material(
            child: screen ?? Center(child: SizedBox(width: 160, height: 90, child: Picture(links, isCover: true))),
          ),
        ),
      ),
    );
  }

  Future<void> wait(WidgetTester tester, {int seconds = 1}) async {
    for (var step = 0; step < seconds * 4; step++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  bool isShown(WidgetTester tester) =>
      tester.renderObjectList<RenderImage>(find.byType(RawImage)).any((object) => object.image != null);

  testWidgets('обложка видна', (tester) async {
    await start(tester);
    await wait(tester);
    expect(isShown(tester), isTrue);
  });

  testWidgets('сеть вернулась — обложка появляется сама', (tester) async {
    isOnline = false;
    await start(tester);
    await wait(tester, seconds: 3);
    expect(isShown(tester), isFalse);
    isOnline = true;
    await wait(tester, seconds: 40);
    expect(isShown(tester), isTrue);
  });

  for (final isCombat in [false, true]) {
    testWidgets('обложка на карточке, боевой режим: $isCombat', (tester) async {
      final card = VideoCard(
        video: const Video(id: 'a', title: 'Ночной джаз', channel: 'Канал'),
        onSelect: () {},
      );
      await start(
        tester,
        isCombat: isCombat,
        screen: Align(alignment: Alignment.topCenter, child: card),
      );
      await wait(tester);
      // Настройки пишутся на диск с задержкой.
      await wait(tester, seconds: 5);
      expect(asked, [isCombat ? 'mqdefault.jpg' : 'hq720.jpg']);
      expect(isShown(tester), isTrue);
    });
  }

  testWidgets('самоконтроль видит пропавшие обложки и молчит об исправных', (tester) async {
    Iterable<String> odd() => ScreenSense.look()!.oddities.map((oddity) => oddity.what);
    isOnline = false;
    await start(tester);
    await wait(tester);
    expect(odd(), contains('картинки не загрузились'));
    isOnline = true;
    await wait(tester, seconds: 40);
    expect(odd(), isNot(contains('картинки не загрузились')));
  });
}
