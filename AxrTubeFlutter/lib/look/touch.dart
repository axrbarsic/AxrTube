import 'dart:async';

import 'package:flutter/services.dart';

/// Отклик телефона под пальцем. Экран называет смысл действия, сила выбирается здесь.
enum Touch {
  /// Переключили вкладку, фильтр, настройку.
  choice(HapticFeedback.selectionClick),

  /// Открыли ролик, канал, список.
  open(HapticFeedback.lightImpact),

  /// Главное действие: пуск, перемотка, оценка, сохранение.
  act(HapticFeedback.mediumImpact),

  /// Удалили.
  drop(HapticFeedback.heavyImpact),
  success(HapticFeedback.successNotification),
  warning(HapticFeedback.warningNotification),
  failure(HapticFeedback.errorNotification);

  const Touch(this._run);

  final Future<void> Function() _run;

  static final _clock = Stopwatch()..start();
  static (Touch, Duration)? _last;

  /// Вложенные кнопки не должны отозваться на одно касание дважды.
  void call() {
    final now = _clock.elapsed;
    if (_last case (final touch, final time) when touch == this && now - time < const Duration(milliseconds: 35)) {
      return;
    }
    _last = (this, now);
    unawaited(_run());
  }
}
