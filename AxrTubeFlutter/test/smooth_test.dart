import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:axrtube/app/services.dart';
import 'package:axrtube/feed/combat_card.dart';
import 'package:axrtube/feed/combat_cover.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/feed/video_card.dart';
import 'package:axrtube/look/glass.dart';
import 'package:axrtube/look/halo.dart';
import 'package:axrtube/look/look.dart';
import 'package:axrtube/look/picked.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';
import 'fonts.dart';

/// Прокрутка не должна заставлять телефон заново делать дорогую работу.
void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync());
  tearDown(() {
    Glass.rests = Platform.isAndroid;
    folder.deleteSync(recursive: true);
  });

  Future<Services> show(WidgetTester tester, Widget screen, {bool isCombat = false, Appearance? theme}) async {
    final client = MockClient((_) async => http.Response('', 404));
    final services = Services(device: FakeDevice(folder), player: FakePlayer(), client: client, folder: folder);
    services.settings
      ..combatMode = isCombat
      ..appearance = theme;
    await tester.pumpWidget(
      MaterialApp(
        theme: Look.choose(services.settings, Brightness.dark).theme,
        home: Scope(
          services: services,
          child: Material(child: screen),
        ),
      ),
    );
    return services;
  }

  testWidgets('ореол размывается один раз, а не в каждом кадре', (tester) async {
    final title = ValueNotifier('Ночной джаз'), tint = ValueNotifier(Colors.black);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: AnimatedBuilder(
          animation: Listenable.merge([title, tint]),
          builder: (_, _) => HaloStyle(
            shades: [Shadow(color: tint.value, blurRadius: 6)],
            child: Center(child: Halo(child: Text(title.value))),
          ),
        ),
      ),
    );
    final halo = tester.renderObject<RenderHalo>(find.byType(Halo));
    expect(halo.drawings, 1);
    for (var frame = 0; frame < 10; frame++) {
      halo.markNeedsPaint();
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(halo.drawings, 1);
    title.value = 'Другое название';
    await tester.pump();
    expect(halo.drawings, 2);
    tint.value = Colors.white;
    await tester.pump();
    expect(halo.drawings, 3);
    title.value = ' ';
    await tester.pump();
    expect(halo.drawings, 3, reason: 'пустой строке ореол не нужен');
    expect(tester.takeException(), isNull);
  });

  testWidgets('готовый ореол выглядит как прежняя тень', (tester) async {
    await loadFonts();
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    const shades = [Shadow(blurRadius: 6), Shadow(blurRadius: 3)];
    const style = TextStyle(fontFamily: 'Roboto', fontSize: 17, fontWeight: FontWeight.bold, color: Colors.white);
    Widget sheet(Key key, Widget text) => RepaintBoundary(
      key: key,
      child: Container(
        width: 200,
        height: 60,
        alignment: Alignment.center,
        decoration: const BoxDecoration(gradient: LinearGradient(colors: [Colors.orange, Colors.cyan])),
        child: text,
      ),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            sheet(const ValueKey('old'), Text('Ночной джаз', style: style.copyWith(shadows: shades))),
            sheet(
              const ValueKey('new'),
              const HaloStyle(
                shades: shades,
                child: Halo(child: Text('Ночной джаз', style: style)),
              ),
            ),
          ],
        ),
      ),
    );
    final [old, now] = (await tester.runAsync(
      () => Future.wait([
        for (final name in ['old', 'new'])
          () async {
            final sheet = tester.renderObject<RenderRepaintBoundary>(find.byKey(ValueKey(name)));
            final picture = await sheet.toImage(pixelRatio: 2.625);
            if (Platform.environment['SCREEN_SHOTS'] case final folder?) {
              final png = await picture.toByteData(format: ImageByteFormat.png);
              File('$folder/halo_$name.png').writeAsBytesSync(png!.buffer.asUint8List());
            }
            return (await picture.toByteData())!.buffer.asUint8List();
          }(),
      ]),
    ))!;
    var gap = 0, most = 0;
    for (var place = 0; place < old.length; place++) {
      final step = (old[place] - now[place]).abs();
      gap += step;
      if (step > most) most = step;
    }
    // Из 255: разница в среднем меньше одной ступени, а в худшей точке незаметна глазу.
    expect((gap / old.length < 1, most < 40), (true, true), reason: 'в среднем ${gap / old.length}, худшая $most');
  });

  testWidgets('стекло отдыхает, пока листают, и возвращается', (tester) async {
    Glass.rests = true;
    final services = await show(tester, const Center(child: Glass(child: SizedBox(width: 100, height: 50))));
    bool blurs() => tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled;
    expect(blurs(), isTrue);
    services.calm.touch();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(blurs(), isFalse);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 200));
    expect((services.calm.isBusy, blurs()), (false, true));
    await tester.pumpAndSettle();
  });

  testWidgets('карточка строится заново только из-за своего', (tester) async {
    const video = Video(id: 'a', title: 'Ночной джаз', channel: 'Канал', duration: Duration(minutes: 10));
    final services = await show(
      tester,
      Center(
        child: VideoCard(video: video, onSelect: () {}),
      ),
    );
    State state() => tester.state(find.byWidgetPredicate((widget) => widget is Picked));
    bool isDirty() => (state().context as Element).dirty;
    services.news.visit();
    services.settings.autoplay = !services.settings.autoplay;
    expect(isDirty(), isFalse);
    services.settings.combatMode = true;
    expect(isDirty(), isTrue);
    await tester.pump();
    expect(find.byType(CombatCard), findsOneWidget);
    services.saves.download(video);
    await tester.pump();
    expect(find.text('В очереди'), findsOneWidget);
    services.library.cancel(video.id);
    await tester.pump();
    expect(find.text('В очереди'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 5));
  });

  testWidgets('в светлой теме боевая карточка с обложкой тёмная, без обложки светлая', (tester) async {
    const video = Video(id: 'video000001', title: 'Ночной джаз', channel: 'Канал', duration: Duration(minutes: 9));
    Future<Services> card(Appearance theme) async {
      final services = await show(
        tester,
        Center(
          child: VideoCard(video: video, onSelect: () {}),
        ),
        isCombat: true,
        theme: theme,
      );
      await tester.pumpAndSettle();
      return services;
    }

    Color? title() => tester.widget<Text>(find.text('Ночной джаз')).style?.color;
    Color? dots() => tester.widget<Icon>(find.byIcon(Icons.more_vert)).color;
    CombatVeil veil() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.foregroundPainter)
        .whereType<CombatVeil>()
        .single;

    final services = await card(Appearance.light);
    expect((title(), dots()), (Look.frame.primary, Look.frame.primary));
    expect((veil().color, veil().isLit), (Look.frame.background, true));
    services.settings.combatCovers = false;
    await tester.pumpAndSettle();
    expect((title(), dots()), (Look.light.primary, Look.light.primary));
    expect(find.byType(CombatCover), findsNothing);
    services.settings.combatCovers = true;

    await tester.pumpWidget(const SizedBox());
    await card(Appearance.dark);
    expect((title(), veil().isLit), (Look.dark.primary, false));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 5));
  });

  test('сложенная дымка не светлее двух прежних слоёв', () {
    const plain = CombatVeil(Colors.black, isDeep: false), deep = CombatVeil(Colors.black, isDeep: true);
    for (final opacity in [0.86, 0.68, 0.34]) {
      expect(plain.depth(opacity), opacity);
      final two = Color.alphaBlend(
        Colors.black.withValues(alpha: 0.27),
        Color.alphaBlend(Colors.black.withValues(alpha: opacity), Colors.white),
      );
      expect(1 - deep.depth(opacity), closeTo(two.r, 0.001));
    }
  });
}
