import 'package:axrtube/sense/jerk_sense.dart';
import 'package:flutter_test/flutter_test.dart';

/// Один застрявший кадр средняя частота прячет, а журнал обязан назвать.
void main() {
  const smooth = (wait: 500, build: 2000, raster: 4000);

  test('ровные кадры в журнал не попадают', () {
    final sense = JerkSense();
    for (var i = 0; i < 500; i++) {
      sense.add(smooth);
    }
    expect(sense.tell(isBusy: false), isNull);
  });

  test('один рывок среди ровных кадров назван вместе с причиной', () {
    final sense = JerkSense();
    for (final (cost, cause) in [
      ((wait: 180000, build: 2000, raster: 4000), 'рывок 182 мс, поток экрана был занят'),
      ((wait: 0, build: 40000, raster: 4000), 'рывок 40 мс, долго строили экран'),
      ((wait: 0, build: 2000, raster: 60000), 'рывок 60 мс, долго рисовали'),
    ]) {
      sense
        ..add(smooth)
        ..add(cost)
        ..add(smooth);
      expect(sense.tell(isBusy: false), startsWith(cause));
      expect(sense.tell(isBusy: false), isNull, reason: 'об одном рывке говорят один раз');
    }
  });

  test('во время прокрутки рывки копятся и уходят одной строкой, даже если листают без остановки', () {
    final sense = JerkSense();
    for (var i = 0; i < 4; i++) {
      sense.add((wait: 0, build: 0, raster: 30000));
      expect(sense.tell(isBusy: true), isNull);
    }
    expect(sense.tell(isBusy: true), endsWith('всего рывков 4 на 120 мс'));
  });

  test('сон телефона рывком не считается', () {
    final sense = JerkSense()..add((wait: 60000000, build: 0, raster: 0));
    expect(sense.tell(isBusy: false), isNull);
  });
}
