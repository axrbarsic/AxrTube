import 'dart:math';

/// Сколько занял один кадр, в микросекундах. [wait] — кадр пора было готовить, а поток экрана был занят чужим.
typedef FrameCost = ({int wait, int build, int raster});

/// Ловит отдельные рывки. Средняя частота их прячет: один застрявший кадр из ста восьмидесяти на ней не виден,
/// а глаз его замечает. Каждый рывок попадает в счёт, но в журнал они уходят пачками, чтобы он сам не тормозил.
class JerkSense {
  /// Три кадра при 120 Гц: такую остановку уже видно. Дольше [_asleep] телефон не тормозил, а спал.
  static const _seen = 25000, _asleep = 10000000;

  /// Пачка ждёт паузы в прокрутке, но не дольше стольких проверок.
  static const _patience = 5;

  final _found = <FrameCost>[];
  int _turns = 0;

  void add(FrameCost cost) {
    final length = _length(cost);
    if (length >= _seen && length < _asleep) _found.add(cost);
  }

  /// Раз в секунду: строка для журнала, если есть о чём сказать.
  String? tell({required bool isBusy}) {
    if (_found.isEmpty || isBusy && ++_turns < _patience) return null;
    _turns = 0;
    final worst = _found.reduce((a, b) => _length(a) >= _length(b) ? a : b), count = _found.length;
    final total = _found.fold(0, (sum, one) => sum + _length(one));
    _found.clear();
    return [
      'рывок ${_millis(_length(worst))} мс, ${_cause(worst)}',
      'ожидание ${_millis(worst.wait)}, сборка ${_millis(worst.build)}, отрисовка ${_millis(worst.raster)}',
      if (count > 1) 'всего рывков $count на ${_millis(total)} мс',
    ].join('; ');
  }

  /// Приложение свернули: дальше кадров не будет, а накопленное уже не к месту.
  void sleep() {
    _found.clear();
    _turns = 0;
  }

  /// Сборка и отрисовка идут в разных потоках, поэтому не складываются.
  static int _length(FrameCost cost) => max(cost.wait + cost.build, cost.raster);

  static String _cause(FrameCost cost) {
    if (cost.raster >= cost.wait + cost.build) return 'долго рисовали';
    return cost.wait > cost.build ? 'поток экрана был занят' : 'долго строили экран';
  }

  static int _millis(int micros) => (micros / 1000).round();
}
