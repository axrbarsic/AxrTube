/// Решения человека, которые надо донести до YouTube: оценка, подписка, «Смотреть позже».
/// Кнопка меняется сразу, а запросы об одном и том же идут по одному: сколько бы раз ни нажали, YouTube узнает
/// последнее. Ответ, спрошенный до нажатия, решение не перебивает.
class Decisions<T extends Object> {
  Decisions(this._send);

  /// YouTube ещё какое-то время показывает прежнее состояние, поэтому свежее решение важнее его ответа.
  static const settling = Duration(minutes: 2);

  final Future<void> Function(String id, T wanted) _send;
  final _wanted = <String, T>{};
  final _busy = <String>{};

  /// Ответам YouTube, спрошенным не позже этого времени, верить нельзя.
  final _deafUntil = <String, DateTime>{};

  /// Решение ещё в пути.
  bool isBusy(String id) => _busy.contains(id);

  /// Можно ли верить ответу YouTube, спрошенному в [asked].
  bool trusts(String id, DateTime asked) {
    final deaf = _deafUntil[id];
    return !isBusy(id) && (deaf == null || asked.isAfter(deaf));
  }

  void _distrust(String id, DateTime until) {
    final deaf = _deafUntil[id];
    if (deaf == null || until.isAfter(deaf)) _deafUntil[id] = until;
  }

  /// Доносит решение. [before] — что было до нажатия, [onRefused] получает то, что осталось в YouTube;
  /// `null` в обоих случаях — неизвестно.
  /// `true` — донесено, `null` — об итоге скажет нажатие, которое сделали раньше.
  Future<bool?> make(String id, T wanted, {required T? before, required void Function(T? left) onRefused}) async {
    _wanted[id] = wanted;
    if (!_busy.add(id)) return null;
    var left = before;
    try {
      while (true) {
        final next = _wanted[id];
        // Пока решение было в пути, всё забыли: человек вышел из аккаунта.
        if (next == null) return null;
        if (next == left) return true;
        try {
          await _send(id, next);
          left = next;
          _distrust(id, DateTime.now().add(settling));
        } on Exception {
          if (_wanted[id] != next) continue;
          onRefused(left);
          return false;
        }
      }
    } finally {
      _busy.remove(id);
      _wanted.remove(id);
      // Вопросы, заданные до этой минуты, могли увидеть середину пути.
      _distrust(id, DateTime.now());
    }
  }

  void forget() {
    _wanted.clear();
    _deafUntil.clear();
  }
}
