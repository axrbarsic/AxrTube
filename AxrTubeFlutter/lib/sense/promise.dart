/// Обещание приложения человеку: «нажали пуск — звук идёт». Причина поломки может быть любой, даже та,
/// о которой никто не подумал: в журнал попадает сам факт, что обещание не выполнено. Устроено как в Swift.
class Promise {
  Promise(this.name, this.patience);

  final String name;

  /// Сколько можно подождать, прежде чем это станет глюком.
  final Duration patience;
  DateTime? _since;
  bool _isBroken = false;

  /// О каждой поломке говорит один раз, потом один раз о её конце.
  Outcome? check(DateTime now, {required bool isKept}) {
    final since = _since;
    if (isKept) {
      final outcome = _isBroken && since != null ? Restored(now.difference(since)) : null;
      reset();
      return outcome;
    }
    if (since == null) {
      _since = now;
      return null;
    }
    if (_isBroken || now.difference(since) < patience) return null;
    _isBroken = true;
    return const Broken();
  }

  /// Ждать больше нечего: ролик сменился, встал на паузу или приложение спало.
  void reset() {
    _since = null;
    _isBroken = false;
  }
}

sealed class Outcome {
  const Outcome();
}

class Broken extends Outcome {
  const Broken();
}

class Restored extends Outcome {
  const Restored(this.after);

  final Duration after;
}
