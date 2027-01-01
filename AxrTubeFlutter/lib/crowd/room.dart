/// Кто и когда говорит, сколько бы людей ни было. Людей различаем, но не узнаём: у них только номера.
class Room {
  final _turns = <({int who, int from, int to})>[];
  final _heights = <int, int>{};

  /// Обычная высота голоса, герцы; `null` — слышно ещё мало.
  int? heightOf(int who) => _heights[who];

  Set<int> get people => {for (final turn in _turns) turn.who};

  /// Строки от телефона: сколько прежних отрезков в силе, новые отрезки и высота голосов.
  void read(String lines) {
    for (final line in lines.split('\n')) {
      final parts = line.split('\t'), numbers = [for (final part in parts.skip(1)) int.tryParse(part) ?? 0];
      switch ((parts.first, numbers)) {
        case ('keep', [final count]) when count < _turns.length:
          _turns.length = count;
        case ('turn', [final who, final from, final to]):
          _turns.add((who: who, from: from, to: to));
        case ('voice', [final who, final height]):
          _heights[who] = height;
      }
    }
  }

  /// Кто говорил в этом промежутке дольше всех; `null` — никто.
  int? speaker(Duration start, Duration end) {
    final long = <int, int>{};
    for (final turn in _turns) {
      final from = turn.from > start.inMilliseconds ? turn.from : start.inMilliseconds;
      final to = turn.to < end.inMilliseconds ? turn.to : end.inMilliseconds;
      if (to > from) long[turn.who] = (long[turn.who] ?? 0) + to - from;
    }
    return long.isEmpty ? null : long.entries.reduce((one, two) => one.value >= two.value ? one : two).key;
  }
}
