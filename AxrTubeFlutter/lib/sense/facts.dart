import '../core/saved_map.dart';
import '../journal/journal.dart';

/// Замеры обычных дел: пуск ролика, ленты, стенограммы. Программа сама запоминает, сколько каждое занимает
/// на этом телефоне, и замечает, когда вышло намного дольше обычного или когда отказы пошли подряд.
/// Те же строки `[fact]` пишет версия на Swift, поэтому обе можно сравнить: `Tools/compare_apps.py`.
class Facts {
  Facts(this._memory);

  /// Куда сообщают все части приложения; в тестах замеров нет.
  static Facts? shared;

  static const _log = AppLog('Fact'), _remembered = 40, _enough = 8, _failuresInRow = 3;

  /// Меньшую разницу человек не заметит.
  static const _noticeable = Duration(milliseconds: 1500);

  final SavedMap _memory;
  final _failures = <String, int>{};
  int _wake = 0;

  /// Засекает [work], если замеры включены.
  static Future<T> timed<T>(String name, Future<T> Function() work) => shared?._timed(name, work) ?? work();

  Future<T> _timed<T>(String name, Future<T> Function() work) async {
    final done = begin(name);
    try {
      final result = await work();
      done(isFine: true);
      return result;
    } on Object {
      done(isFine: false);
      rethrow;
    }
  }

  /// Начинает замер; вызвать ответ, когда дело кончилось. Замер, который прервал сон телефона, не считается.
  void Function({required bool isFine}) begin(String name) {
    final clock = Stopwatch()..start(), wake = _wake;
    return ({required isFine}) {
      if (!clock.isRunning) return;
      clock.stop();
      if (wake == _wake) isFine ? took(name, clock.elapsed) : failed(name);
    };
  }

  /// Приложение свернули: начатое больше ни о чём не говорит.
  void sleep() => _wake++;

  void took(String name, Duration time) {
    _failures.remove(name);
    final spent = time.inMilliseconds, known = [...?(_memory[name] as List<Object?>?)?.whereType<int>()];
    _log.notice('[fact] $name: $spent мс');
    if (known.length >= _enough) {
      final usual = ([...known]..sort())[known.length ~/ 2];
      if (spent > usual * 3 && spent - usual > _noticeable.inMilliseconds) {
        _log.error('[norm] $name: намного дольше обычного | $spent мс, обычно $usual мс');
      }
    }
    _memory[name] = [...known.skip(known.length >= _remembered ? 1 : 0), spent];
  }

  void failed(String name) {
    _log.notice('[fact] $name: отказ');
    final count = _failures[name] = (_failures[name] ?? 0) + 1;
    if (count == _failuresInRow) _log.error('[norm] $name: отказ $_failuresInRow раза подряд');
  }
}
