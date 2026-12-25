import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'playback.dart';
import 'touch.dart';

/// Жесты поверх видео: касание, двойное у края, удержание и движение вверх-вниз.
class StageGestures extends StatefulWidget {
  const StageGestures({
    required this.playback,
    required this.hands,
    required this.onSeek,
    required this.onDrag,
    required this.onSwipe,
    super.key,
  });

  final Playback playback;
  final StageHands hands;

  /// Сколько секунд перемотано подряд.
  final ValueChanged<int> onSeek;

  /// Палец ведут вниз; 0 — отпустили.
  final ValueChanged<double> onDrag;
  final void Function({required bool isDown}) onSwipe;

  @override
  State<StageGestures> createState() => _StageGesturesState();
}

class _StageGesturesState extends State<StageGestures> {
  final _seek = TapSeek();
  final _clock = Stopwatch()..start();
  Timer? _settling;
  Offset _drag = Offset.zero, _place = Offset.zero;

  void _jump() {
    final isForward = _place.dx >= (context.size?.width ?? 0) / 2;
    HapticFeedback.lightImpact();
    unawaited(widget.playback.skip(Duration(seconds: isForward ? TapSeek.step : -TapSeek.step)));
    // Появившиеся кнопки перехватили бы следующее касание.
    widget.hands.hide();
    widget.onSeek(_seek.add(_clock.elapsed, isForward: isForward));
    // Пока перемотка идёт, каждое касание считается сразу, второго не ждём.
    _settling?.cancel();
    _settling = Timer(TapSeek.window, () => setState(() {}));
    setState(() {});
  }

  void _hurry({required bool isOn}) {
    if (isOn == widget.hands.isHurrying) return;
    widget.hands.setHurrying(isOn: isOn);
    unawaited(widget.playback.hurry(isOn: isOn));
  }

  void _end({bool isCancelled = false}) {
    final drag = _drag;
    _drag = Offset.zero;
    widget.onDrag(0);
    // Короткое движение — случайность; движение вбок плеер не понимает, как и YouTube.
    final isSwipe = drag.dy.abs() > 40 && drag.dy.abs() > drag.dx.abs();
    if (!isCancelled && isSwipe) widget.onSwipe(isDown: drag.dy > 0);
  }

  @override
  void dispose() {
    _settling?.cancel();
    if (widget.hands.isHurrying) unawaited(widget.playback.hurry(isOn: false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (touch) => _place = touch.localPosition,
    onTap: () {
      if (_seek.isRunning(_clock.elapsed)) return _jump();
      HapticFeedback.selectionClick();
      widget.hands.toggle();
    },
    onDoubleTapDown: _seek.isRunning(_clock.elapsed) ? null : (touch) => _place = touch.localPosition,
    onDoubleTap: _seek.isRunning(_clock.elapsed) ? null : _jump,
    onLongPressStart: (_) => _hurry(isOn: true),
    onLongPressEnd: (_) => _hurry(isOn: false),
    onLongPressCancel: () => _hurry(isOn: false),
    onPanUpdate: (drag) {
      _drag += drag.delta;
      if (_drag.dy.abs() > _drag.dx.abs()) widget.onDrag(_drag.dy < 0 ? 0 : _drag.dy);
    },
    onPanEnd: (_) => _end(),
    onPanCancel: () => _end(isCancelled: true),
    child: const SizedBox.expand(),
  );
}
