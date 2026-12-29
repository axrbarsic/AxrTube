import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:axrtube/app/services.dart';
import 'package:axrtube/feed/combat_banner.dart';
import 'package:axrtube/feed/combat_card.dart';
import 'package:axrtube/feed/combat_cover.dart';
import 'package:axrtube/feed/marks.dart';
import 'package:axrtube/feed/thumbnail.dart';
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

  testWidgets('в светлой теме обложка боевой карточки стоит слева от текста, высота у всех одна', (tester) async {
    const long = Video(
      id: 'video000001',
      title: 'Очень длинное название ролика, которое не помещается в две строки и поэтому обрывается',
      channel: 'Канал',
      views: 5,
      duration: Duration(minutes: 9),
    );
    const short = Video(id: 'video000002', title: 'Джаз');
    final services = await show(
      tester,
      Column(
        children: [
          for (final video in [long, short]) VideoCard(video: video, onSelect: () {}),
        ],
      ),
      isCombat: true,
      theme: Appearance.light,
    );
    await tester.pump();
    final banners = find.byType(CombatBanner);
    expect(banners, findsNWidgets(2));
    expect(tester.getSize(banners.first), tester.getSize(banners.last));
    expect(tester.getRect(find.byType(Thumbnail).last).right, lessThan(tester.getRect(find.text('Джаз')).left));
    expect(tester.widget<Thumbnail>(find.byType(Thumbnail).first).isLight, isTrue, reason: 'обложка мелкая');
    expect(find.textContaining('5 просм.'), findsOneWidget);
    // Шкала просмотренного одна и тянется под всем баннером, а не под обложкой.
    unawaited(services.playback.open(long));
    await tester.pump();
    await tester.pump();
    final bar = tester.getRect(find.byType(PlayingBar)), banner = tester.getRect(banners.first);
    expect(bar.width, greaterThan(banner.width - 30));
    expect(bar.bottom, greaterThan(banner.bottom - 10));
    // Обложки выключены: остаётся карточка из одного текста.
    services.settings.combatCovers = false;
    await tester.pump();
    expect((banners.evaluate().length, find.byType(CombatCard).evaluate().length), (0, 2));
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
