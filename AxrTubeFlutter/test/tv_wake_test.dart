import 'package:axrtube/tv/tv_wake.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<Object?> asked;
  late int looks;
  setUp(() => (asked, looks) = ([], 0));

  /// Телевизор просыпается к [opens]-му взгляду.
  TvWake wake({int opens = 3, bool isAsleep = true}) {
    var sleeps = isAsleep;
    return TvWake(
      (order) async {
        final what = (order! as Map)['do'];
        if (what != 'look') asked.add(what);
        if (what == 'look' && ++looks >= opens) sleeps = false;
        // Между сторожем и приложением бывает миг тишины.
        if (what == 'look' && looks == opens - 1) return null;
        return sleeps ? {'asleep': true, 'position': 0, 'buffered': 0} : {'whose': 'mine', 'did': what};
      },
      every: const Duration(milliseconds: 5),
      patience: const Duration(milliseconds: 200),
    );
  }

  test('ролик доходит до закрытого приложения с одного нажатия', () async {
    expect(await wake().tell({'do': 'open'}), {'whose': 'mine', 'did': 'open'});
    expect(asked, ['open', 'wake', 'open']);
  });

  test('открытое приложение не будим, а паузой и взглядом спящее не поднимаем', () async {
    await wake(isAsleep: false).tell({'do': 'open'});
    expect(asked, ['open']);
    asked.clear();
    final sleepy = wake(opens: 99);
    await sleepy.tell({'do': 'pause'});
    await sleepy.tell({'do': 'look'});
    expect(asked, ['pause']);
  });

  test('две просьбы подряд будят один раз', () async {
    final tv = wake();
    await Future.wait([
      tv.tell({'do': 'take'}),
      tv.tell({'do': 'open'}),
    ]);
    expect(asked.where((one) => one == 'wake'), hasLength(1));
  });

  test('передумали, пока телевизор просыпался: ролик там не начнётся', () async {
    final tv = wake(), answer = tv.tell({'do': 'open'});
    await Future<void>.delayed(const Duration(milliseconds: 2));
    expect((await tv.tell({'do': 'look'}))! as Map, containsPair('loading', true));
    await tv.tell({'do': 'stop'});
    expect(await answer, isNull);
    expect(asked.where((one) => one == 'open'), hasLength(1));
  });

  test('приложение не открылось: ждём не вечно', () async {
    expect(await wake(opens: 9999).tell({'do': 'open'}), isNull);
  });
}
