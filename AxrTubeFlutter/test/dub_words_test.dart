import 'package:axrtube/dub/dub_link.dart';
import 'package:axrtube/dub/dub_words.dart';
import 'package:axrtube/dub/phrases.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Duration at(num seconds) => Duration(milliseconds: (seconds * 1000).round());
  Phrase phrase(int from, String text) => (start: at(from), end: at(from + 5), text: text);
  late DubWords words;
  List<(num, num, String)> seen() => [
    for (final cue in words.value!.cues) (cue.start.inMilliseconds / 1000, cue.end.inMilliseconds / 1000, cue.text),
  ];

  setUp(() {
    words = DubWords()..begin('a', [phrase(0, 'Раз.'), phrase(5, 'Два.'), phrase(10, 'Три.'), phrase(60, 'Конец.')]);
  });

  test('пока расписания нет, стенограмма обычная; дальше идёт по часам голоса', () {
    expect(words.value, isNull);
    words.plan({0: (start: at(2), end: at(8)), 1: (start: at(8.1), end: at(13))}, at(0));
    expect(seen(), [(2, 8, 'Раз.'), (8.1, 13, 'Два.'), (13, 15, 'Три.'), (60, 65, 'Конец.')]);
  });

  test('пропущенное голосом не показывается', () {
    words.plan({0: (start: at(2), end: at(9)), 2: (start: at(10), end: at(15))}, at(0));
    expect(seen().map((one) => one.$3), ['Раз.', 'Два.', 'Три.', 'Конец.']);
    words.plan({0: (start: at(2), end: at(10)), 2: (start: at(10), end: at(15))}, at(0));
    expect(seen().map((one) => one.$3), ['Раз.', 'Три.', 'Конец.']);
  });

  test('далёкое не перекладывает текст, близкое перекладывает', () {
    words.plan({0: (start: at(0), end: at(5))}, at(0));
    var turns = 0;
    words
      ..addListener(() => turns++)
      ..plan({0: (start: at(0), end: at(5)), 3: (start: at(62), end: at(66))}, at(0));
    expect(turns, 0);
    words.plan({3: (start: at(62), end: at(66))}, at(55));
    expect((turns, seen().last), (1, (62, 66, 'Конец.')));
  });

  test('непереведённого не видно, перевод появляется сам', () {
    words
      ..begin('b', [phrase(0, ''), phrase(5, '')])
      ..tell({0: 'Первая.'}, at(0));
    expect(seen(), [(0, 5, 'Первая.')]);
    words.tell({1: 'Вторая.'}, at(0));
    expect(seen(), hasLength(2));
    words.clear();
    expect(words.value, isNull);
  });

  test('касание перематывает к началу фразы в ролике, а не туда, где её говорит голос', () {
    words.plan({1: (start: at(8), end: at(12))}, at(0));
    expect(words.origin(at(9)), at(5));
    expect(words.origin(at(40)), at(40));
  });

  test('расписание приходит тройками', () {
    expect(SystemDub.slots([3, 1500, 2500, 4]), {3: (start: at(1.5), end: at(2.5))});
    expect(SystemDub.slots(null), isEmpty);
  });
}
