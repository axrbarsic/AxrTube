import 'package:axrtube/dub/dub_note.dart';
import 'package:axrtube/tv/axr_mark.dart';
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
          backgroundColor: Color(0xFFD8DCE0),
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
    final glow = tester.widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity)).map((one) => one.opacity);
    expect(glow, [1, lessThan(1), 1], reason: 'ярче, когда голос говорит');
    final backing = find.descendant(of: find.byType(DubBadge), matching: find.byType(DecoratedBox));
    expect(backing, findsNothing, reason: 'без рамки и подложки');
    final marks = tester.widgetList<AxrMark>(find.byType(AxrMark)).map((mark) => mark.isOn);
    expect(marks, everyElement(isTrue), reason: 'красный, как логотип');
    final inks = tester.widgetList<Text>(find.byType(Text)).map((text) => text.style!.color);
    expect(inks, everyElement(Colors.white));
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
