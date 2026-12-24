import 'dart:ui';

/// Считает настоящие кадры: сколько показано за последнюю секунду и сколько опоздало.
class FrameMeter {
  static const _second = Duration(seconds: 1);

  final _shown = <Duration>[];
  final _late = <Duration>[];

  int get perSecond => _shown.length;
  int get latePerSecond => _late.length;

  void add(FrameTiming frame, {required double refreshRate}) => record(
    at: Duration(microseconds: frame.timestampInMicroseconds(FramePhase.rasterFinish)),
    work: frame.buildDuration > frame.rasterDuration ? frame.buildDuration : frame.rasterDuration,
    refreshRate: refreshRate,
  );

  void record({required Duration at, required Duration work, required double refreshRate}) {
    _shown.add(at);
    if (work.inMicroseconds > 1e6 / refreshRate) _late.add(at);
    for (final list in [_shown, _late]) {
      list.removeWhere((time) => at - time >= _second);
    }
  }
}

/// Подбирает чёткость эффекта: плавность важнее мелких деталей.
class EffectSharpness {
  static const lowest = 0.25, highest = 0.75;

  double value = 0.5;
  int _calm = 0;

  /// Вызывается раз в секунду.
  void adapt({required int shown, required int late, required double refreshRate}) {
    if (late > shown * 0.05) {
      _calm = 0;
      value = (value * 0.85).clamp(lowest, highest);
    } else if (++_calm >= 5 && late == 0) {
      // Поднимаем редко и понемногу, иначе чёткость заметно дышала бы.
      _calm = 0;
      value = (value * 1.06).clamp(lowest, highest);
    }
  }
}
