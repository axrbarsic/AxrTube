import 'package:axrtube/dub/dub_note.dart';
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
}
