import 'dart:async';

import 'package:axrtube/downloads/piece_stream.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final links = [for (var index = 0; index < 20; index++) Uri.parse('s:$index')];
  int number(Uri link) => int.parse(link.path);

  test('порядок верный, медленный кусок не останавливает остальные', () async {
    final slow = Completer<void>(), done = <int>[];
    var working = 0, most = 0;
    final stream = PieceStream<int>(links, (link) async {
      most = ++working > most ? working : most;
      if (number(link) == 0) await slow.future;
      await Future<void>.delayed(Duration.zero);
      working--;
      done.add(number(link));
      return number(link);
    }, hands: () => 4);
    final first = stream.take();
    await pumpEventQueue();
    // Первый ещё в пути, а три руки уже набрали запас вперёд, но не больше отведённого.
    expect((done.contains(0), done.length), (false, 12));
    slow.complete();
    final got = [await first];
    while (!stream.isEmpty) {
      got.add(await stream.take());
    }
    expect(got, [for (var index = 0; index < 20; index++) index]);
    expect(most, 4);
  });

  test('после отказа и остановки новых запросов нет', () async {
    final asked = <int>[];
    final stream = PieceStream<int>(links, (link) async {
      asked.add(number(link));
      if (number(link) == 1) throw const FormatException('отказ');
      return number(link);
    }, hands: () => 2);
    expect(await stream.take(), 0);
    await expectLater(stream.take(), throwsFormatException);
    final before = asked.length;
    await pumpEventQueue();
    expect(asked.length, before);
    expect(before, lessThan(6));
  });
}
