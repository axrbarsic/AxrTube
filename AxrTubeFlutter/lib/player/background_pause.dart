import 'dart:async';

import 'package:flutter/widgets.dart';

import '../settings/settings.dart';
import 'playback.dart';

/// Без «Фонового воспроизведения» звук умолкает, когда приложение свернули или погасили экран.
/// Видео в окошке остаётся на экране и продолжает идти.
class BackgroundPause {
  BackgroundPause(Playback playback, Settings settings)
    : _watch = AppLifecycleListener(
        onHide: () {
          if (!settings.playsInBackground) unawaited(playback.pause());
        },
      );

  final AppLifecycleListener _watch;

  void dispose() => _watch.dispose();
}
