import 'package:axrtube/dub/dub_note.dart';
import 'package:axrtube/tv/tv_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts.dart';
import 'shots.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('знак нашего перевода: ждёт, включён, говорит', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 221));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: Color(0xFF6B7480),
          body: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              DubBadge(text: 'Качаю переводчик 63%', isOn: false, isTalking: false),
              DubBadge(text: 'По-русски', isOn: true, isTalking: false),
              DubBadge(text: 'По-русски', isOn: true, isTalking: true),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final shades = tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .map((one) => (one.decoration! as BoxDecoration).boxShadow!.single.color.a);
    expect(shades.take(2), everyElement(0));
    expect(shades.last, greaterThan(0));
    await shoot(tester, 'dub-note');
  });

  testWidgets('телевизор: знак стоит в правом углу, пока ролик говорит по-русски', (tester) async {
    await tester.binding.setSurfaceSize(const Size(960, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final isLost = ValueNotifier(false);
    final talks = ValueNotifier<bool?>(null);
    addTearDown(talks.dispose);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xFF6B7480),
          body: Stack(
            fit: StackFit.expand,
            children: [
              const Center(child: Text('Ролик', style: TextStyle(fontSize: 90))),
              TvBadge(talks, isLost),
            ],
          ),
        ),
      ),
    );
    expect(find.text('По-русски'), findsNothing);
    talks.value = true;
    await tester.pumpAndSettle();
    final place = tester.getRect(find.byType(DubBadge));
    expect((place.right, place.top), (960 - 48, 27));
    await shoot(tester, 'tv-badge');
  });
}
