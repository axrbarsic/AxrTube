import 'dart:math';

import '../youtube/errors.dart';
import '../youtube/source_resolver.dart';

/// Поток оборвался посреди ролика: сколько подождать и какие источники больше не пробовать.
class Repairs {
  Repairs({this.step = const Duration(seconds: 1), DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const _most = 8, _outage = Duration(minutes: 15);

  /// Источник, который столько проиграл, был исправен: его адрес просто устарел.
  static const _proven = Duration(seconds: 30);

  final Duration step;
  final DateTime Function() _now;
  final _failures = <String, int>{};
  int _attempts = 0, _checks = 0;
  DateTime? _lostAt;

  /// Первый отказ прощается: вместо устаревшего адреса YouTube даст новый.
  Set<String> get excluded => {
    for (final MapEntry(:key, :value) in _failures.entries)
      if (value >= 2) key,
  };

  void reset() {
    _failures.clear();
    _attempts = _checks = 0;
    _lostAt = null;
  }

  /// Источник отказал, проиграв [played]. `null` — попытки кончились.
  Duration? failed(PlayableSource? source, Duration played) {
    final isProven = played >= _proven;
    if (isProven) _attempts = 0;
    if (source != null) _failures[source.key] = isProven ? 1 : (_failures[source.key] ?? 0) + 1;
    _checks = 0;
    _lostAt = null;
    if (++_attempts > _most) return null;
    return _attempts == 1 ? Duration.zero : step * min(30, 1 << _attempts - 2);
  }

  /// Новый адрес не дали. Без сети ждём её, на другие отказы отвечать повторами нельзя.
  Duration? refused(Object error) {
    if (!isOffline(error)) return null;
    final lost = _lostAt ??= _now();
    return _now().difference(lost) > _outage ? null : step * min(30, 2 << min(_checks++, 4));
  }
}
