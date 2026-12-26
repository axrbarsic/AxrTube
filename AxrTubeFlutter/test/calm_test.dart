import 'dart:io';

import 'package:axrtube/core/calm.dart';
import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/downloads/live_part.dart';
import 'package:axrtube/look/calm_scroll.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  testWidgets('дела ждут паузы, но не вечно', (tester) async {
    final calm = Calm(), done = <String>[];
    calm.later('a', () => done.add('сразу'));
    expect(done, ['сразу']);
    calm.touch();
    calm
      ..later('a', () => done.add('старое'))
      ..later('a', () => done.add('новое'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(done, ['сразу']);
    await tester.pump(const Duration(milliseconds: 60));
    expect(done, ['сразу', 'новое']);
    expect(calm.isBusy, isFalse);

    var isRested = false;
    calm.touch();
    calm.rest().then((_) => isRested = true).ignore();
    for (var step = 0; step < 29; step++) {
      await tester.pump(const Duration(milliseconds: 100));
      calm.touch();
    }
    expect(isRested, isFalse);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect((isRested, calm.isBusy), (true, true), reason: 'листают всё ещё, но терпение кончилось');
    calm.dispose();
  });

  testWidgets('сбой одного дела остальным не мешает', (tester) async {
    final failures = <Object>[], calm = Calm(onFail: failures.add);
    var isDone = false;
    calm
      ..follow(isBusy: true)
      ..later('a', () => throw const FileSystemException('нет места'))
      ..later('b', () => isDone = true)
      ..flush();
    expect((isDone, failures.length), (true, 1));
    calm.dispose();
  });

  testWidgets('считается только прокрутка пальцем', (tester) async {
    final calm = Calm(), scroll = ScrollController();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CalmScroll(
          calm: calm,
          child: ListView(
            controller: scroll,
            children: [for (var row = 0; row < 90; row++) const SizedBox(height: 90)],
          ),
        ),
      ),
    );
    scroll.animateTo(300, duration: const Duration(milliseconds: 200), curve: Curves.linear).ignore();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect((scroll.offset > 0, calm.isBusy), (true, false));
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ListView), const Offset(0, -300), 3000);
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(calm.isBusy, isTrue, reason: 'список ещё катится после броска');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(calm.isBusy, isFalse);
    calm.dispose();
    scroll.dispose();
  });

  testWidgets('запись и проценты ждут паузы', (tester) async {
    final folder = temporaryFolder(), calm = Calm(), file = File('${folder.path}/a.json');
    final map = SavedMap(file, calm: calm), ticks = DownloadTicks(calm);
    var told = 0;
    ticks.addListener(() => told++);
    calm.follow(isBusy: true);
    map['a'] = 1;
    ticks.tick();
    expect((map['a'], file.existsSync(), told), (1, false, 0));
    calm.follow(isBusy: false);
    expect((SavedMap(file)['a'], told), (1, 1));
    ticks.dispose();
    calm.dispose();
    folder.deleteSync(recursive: true);
  });
}
