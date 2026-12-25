import 'dart:async';

import 'package:flutter/foundation.dart';

/// Таймер сна: через заданное число минут останавливает звук.
class SleepTimer extends ValueNotifier<int?> {
  SleepTimer() : super(null);

  static const choices = [15, 30, 45, 60];

  Timer? _waiting;

  void set(int? minutes, VoidCallback action) {
    _waiting?.cancel();
    value = minutes;
    if (minutes == null) return;
    _waiting = Timer(Duration(minutes: minutes), () {
      value = null;
      action();
    });
  }

  @override
  void dispose() {
    _waiting?.cancel();
    super.dispose();
  }
}
