import 'package:flutter/widgets.dart';

import '../journal/journal.dart';
import 'promise.dart';
import 'screen_view.dart';

/// Раз в несколько секунд осматривает экран и записывает странности. На сам экран не влияет: осмотр занимает
/// миллисекунду-две, а если телефон не успевает, становится реже.
class ScreenSense {
  static const _log = AppLog('Sense'), _budget = Duration(milliseconds: 3), _slowest = 8;

  final _seen = <String, Promise>{};
  final _told = <String>{};
  int _step = 1, _turn = 0;

  /// Для проверок: что записано.
  Iterable<String> get told => _told;

  static ScreenView? look() {
    final binding = WidgetsBinding.instance, root = binding.rootElement;
    final view = binding.platformDispatcher.views.firstOrNull;
    if (root == null || view == null || view.physicalSize.isEmpty) return null;
    return ScreenView.look(root, view.physicalSize / view.devicePixelRatio);
  }

  void check(DateTime now) {
    if (++_turn % _step != 0) return;
    final clock = Stopwatch()..start(), view = look();
    clock.stop();
    if (view == null) return;
    if (clock.elapsed > _budget && _step < _slowest) _step *= 2;
    judge(view, now);
  }

  void judge(ScreenView view, DateTime now) {
    final found = {for (final odd in view.oddities) '${odd.what} ${odd.where}'.replaceAll(RegExp(r'\d+'), 'N'): odd};
    _seen.removeWhere((key, promise) {
      if (found.containsKey(key)) return false;
      if (promise.check(now, isKept: true) case Restored(:final after)) {
        _log.notice('[sense] прошло через ${after.inSeconds} с: ${promise.name}');
      }
      return true;
    });
    for (final MapEntry(:key, value: odd) in found.entries) {
      final promise = _seen[key] ??= Promise(odd.what, odd.patience);
      if (promise.check(now, isKept: false) is! Broken) continue;
      // Одна и та же странность за запуск пишется один раз.
      if (_told.add(key)) _log.error('[sense] ${odd.what} | ${odd.where}, на экране ${view.title}');
    }
  }

  /// Приложение свернули: прежние сроки ни о чём не говорят.
  void sleep() => _seen.clear();
}
