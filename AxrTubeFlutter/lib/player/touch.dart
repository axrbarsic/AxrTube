import 'dart:async';

import 'package:flutter/foundation.dart';

/// Перевод пальца на полосе в долю ролика. Касание переносит точно в указанное место.
/// Если же взяться рядом с ползунком и повести, он едет за пальцем без скачка в начале.
class ScrubGrip {
  ScrubGrip({required double finger, required double knob})
    : _start = finger,
      _offset = (finger - knob).abs() <= reach ? knob - finger : 0;

  /// Так далеко от ползунка его ещё можно взять; меньшее движение — дрожание пальца.
  static const reach = 32.0, slop = 5.0;

  final double _start, _offset;
  bool _isDragging = false;

  double fraction(double finger, double width) {
    if ((finger - _start).abs() > slop) _isDragging = true;
    return width <= 0 ? 0 : ((_isDragging ? finger + _offset : finger) / width).clamp(0, 1).toDouble();
  }
}

/// Перемотка касаниями по краям картинки: два касания дают 10 секунд, каждое следующее ещё 10.
class TapSeek {
  static const step = 10, window = Duration(milliseconds: 800);

  int _total = 0;
  Duration? _last;

  bool isRunning(Duration now) => _last != null && now - _last! < window;

  /// Сколько всего перемотано подряд в эту сторону: это число видно на экране.
  int add(Duration now, {required bool isForward}) {
    if (!isRunning(now) || _total > 0 != isForward) _total = 0;
    _last = now;
    return _total += isForward ? step : -step;
  }
}

/// Что сейчас делают с экраном плеера: видны ли кнопки, тянут ли полосу, держат ли палец.
class StageHands extends ChangeNotifier {
  static const _patience = Duration(seconds: 4);

  Timer? _hiding;
  bool areControlsVisible = false, isHurrying = false, isFullScreen = false;

  /// Место под пальцем, пока ведут по полосе.
  Duration? scrub;

  void toggle() => areControlsVisible ? hide() : show();

  void show() {
    areControlsVisible = true;
    _wait();
    notifyListeners();
  }

  void hide() {
    _hiding?.cancel();
    if (!areControlsVisible) return;
    areControlsVisible = false;
    notifyListeners();
  }

  /// Каждое нажатие продлевает показ кнопок. На весь экран до них дальше тянуться.
  void touched() {
    if (areControlsVisible) _wait();
  }

  void _wait() {
    _hiding?.cancel();
    _hiding = Timer(isFullScreen ? _patience * 1.5 : _patience, () => scrub == null ? hide() : _wait());
  }

  void setScrub(Duration? place) {
    if (scrub == place) return;
    scrub = place;
    notifyListeners();
  }

  void setHurrying({required bool isOn}) {
    if (isHurrying == isOn) return;
    isHurrying = isOn;
    notifyListeners();
  }

  @override
  void dispose() {
    _hiding?.cancel();
    super.dispose();
  }
}
