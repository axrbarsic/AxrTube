import 'dart:math';

/// Расход сети на ролик. Служба сообщает общее число байт, а скорость считается по приросту.
class Traffic {
  /// Сколько секунд помнит счётчик и на сколько частей делится секунда.
  static const _window = 60, _parts = 10;

  final _received = <int, double>{};
  int total = 0;

  /// Сколько насчитала служба к прошлому сообщению.
  int _media = 0;
  DateTime? _seen;

  static double _place(DateTime time) => time.millisecondsSinceEpoch * _parts / 1000;

  /// Открыт другой ролик.
  void restart() => total = 0;

  /// Звук и картинка: служба сообщает общее число с начала ролика. Без [isCurrent] она ещё о прошлом.
  void record(int bytes, DateTime now, {bool isCurrent = true}) {
    final fresh = bytes < _media ? bytes : bytes - _media;
    _media = bytes;
    add(isCurrent ? fresh : 0, now);
  }

  /// Всё остальное: страницы, обложки, субтитры, закачки.
  void add(int fresh, DateTime now) {
    final end = _place(now);
    final start = max(min(_seen == null ? end : _place(_seen!), end - 0.001), end - _window * _parts);
    total += fresh;
    _seen = now;
    if (fresh <= 0) return;
    // Байты ложатся равномерно на всё время между двумя сообщениями.
    for (var part = start.floor(); part <= end.floor(); part++) {
      final share = min(end, part + 1) - max(start, part);
      if (share > 0) _received[part] = (_received[part] ?? 0) + fresh * share / (end - start);
    }
    final oldest = end.floor() - (_window + 5) * _parts;
    if (_received.length > (_window + 10) * _parts) _received.removeWhere((part, _) => part < oldest);
  }

  /// Байты за последнюю секунду.
  double speed(DateTime now) {
    final last = _place(now).floor();
    return [for (var part = last - _parts + 1; part <= last; part++) _received[part] ?? 0].fold(0, (a, b) => a + b);
  }

  /// Скорость за последние [seconds], от старой к новой.
  List<double> curve(DateTime now, {int seconds = 30, int points = 90}) => [
    for (var place = points - 1; place >= 0; place--)
      speed(now.subtract(Duration(milliseconds: seconds * 1000 * place ~/ (points - 1)))),
  ];

  /// На кривой за последние полминуты ничего не осталось.
  bool isQuiet(DateTime now) {
    final oldest = _place(now).floor() - (30 + 1) * _parts;
    return !_received.entries.any((part) => part.key >= oldest && part.value > 0);
  }

  // MARK: Надписи

  /// Десятичные единицы, как в тарифах операторов.
  static String bytes(double value) {
    if (value < 999500) return '${(value / 1000).round()} КБ';
    final (scaled, unit) = value < 999500000 ? (value / 1e6, 'МБ') : (value / 1e9, 'ГБ');
    return '${scaled.toStringAsFixed(scaled < 99.95 ? 1 : 0).replaceFirst('.', ',')} $unit';
  }

  /// Килобайты без округления до мегабайт, пока число легко прочитать.
  static String kilobytes(int value) {
    if (value >= 99999500) return bytes(value.toDouble());
    final digits = '${(value / 1000).round()}', cut = digits.length - 3;
    return cut > 0 ? '${digits.substring(0, cut)}\u202F${digits.substring(cut)} КБ' : '$digits КБ';
  }

  /// Верх шкалы меняется ступенями, чтобы график не дышал от каждого куска.
  static double scaleTop(double peak) {
    var top = 50000.0;
    while (top < peak) {
      top *= 2;
    }
    return top;
  }
}
