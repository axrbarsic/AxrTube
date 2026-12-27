/// Что телефон знает о запрете YouTube: когда отказали, до какого времени молчать и когда снова ответили.
/// Адрес в сети у домашних телефонов один, поэтому такими записями они делятся.
class Silence {
  const Silence({this.refusedAt, this.until, this.okAt});

  Silence.read(Map<String, Object?> map)
    : refusedAt = _time(map['refusedAt']),
      until = _time(map['quietUntil']),
      okAt = _time(map['okAt']);

  final DateTime? refusedAt, until, okAt;

  static DateTime? _time(Object? value) => value is int ? DateTime.fromMillisecondsSinceEpoch(value) : null;

  /// Пустое поле значит «стереть».
  Map<String, Object?> toMap() => {
    'refusedAt': refusedAt?.millisecondsSinceEpoch,
    'quietUntil': until?.millisecondsSinceEpoch,
    'okAt': okAt?.millisecondsSinceEpoch,
  };

  /// Самый долгий запрет из ещё действующих. Ответ, пришедший кому угодно после отказа, запрет снимает.
  static DateTime? longest(Iterable<Silence> all, DateTime now) {
    DateTime? found;
    for (final one in all) {
      final until = one.until, refusedAt = one.refusedAt;
      if (until == null || !until.isAfter(now)) continue;
      if (refusedAt != null && all.any((other) => other.okAt?.isAfter(refusedAt) ?? false)) continue;
      if (found == null || until.isAfter(found)) found = until;
    }
    return found;
  }
}
