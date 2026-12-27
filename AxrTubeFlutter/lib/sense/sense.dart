import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/calm.dart';
import '../core/saved_map.dart';
import '../player/playback.dart';
import 'facts.dart';
import 'frame_sense.dart';
import 'playback_sense.dart';
import 'screen_sense.dart';
import 'touch_sense.dart';

/// Самоконтроль: приложение само замечает, что ведёт себя не так, и пишет об этом в журнал. Правила общие
/// для всех экранов, поэтому новый экран попадает под присмотр без единой строчки. Одни часы на всё: в покое
/// стоят, в свёрнутом приложении смотрят только за звуком.
class Sense {
  Sense(Playback playback, SavedMap memory, this._calm, {required String Function() about})
    : _frames = FrameSense(about),
      _playback = PlaybackSense(playback) {
    Facts.shared = Facts(memory);
    _touch.start();
    _frames.start();
    _phases = AppLifecycleListener(onStateChange: _phase);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  final Calm _calm;

  static const _screenEvery = 3;

  final PlaybackSense _playback;
  final _screen = ScreenSense(), _touch = TouchSense();
  final FrameSense _frames;
  late final AppLifecycleListener _phases;
  late final Timer _timer;
  bool _isOnScreen = true;
  int _count = 0;

  void _tick() {
    final now = DateTime.now();
    if (_playback.isNeeded) _playback.check(now, isOnScreen: _isOnScreen);
    // Осмотр обходит весь экран: посреди прокрутки он стоил бы кадра.
    if (_isOnScreen) _frames.check(isBusy: _calm.isBusy, scene: () => 'на экране ${ScreenSense.look()?.title}');
    if (_isOnScreen && !_calm.isBusy && ++_count % _screenEvery == 0) _screen.check(now);
  }

  void _phase(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _isOnScreen = true;
    if (state != AppLifecycleState.paused) return;
    _isOnScreen = false;
    _screen.sleep();
    _frames.sleep();
    Facts.shared?.sleep();
  }

  void dispose() {
    _timer.cancel();
    _phases.dispose();
    _touch.stop();
    _frames.stop();
    _playback.dispose();
    Facts.shared = null;
  }
}
