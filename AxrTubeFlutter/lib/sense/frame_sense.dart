import 'dart:ui';

import 'package:flutter/scheduler.dart';

import '../journal/journal.dart';

/// Следит за плавностью самого интерфейса: сколько кадров даёт экран и сколько из них приложение успевает
/// показать. Считает только сплошное движение: в покое кадров и не должно быть.
class FrameSense {
  FrameSense([this._about = _nothing]);

  /// Чем ещё занят телефон: без этого по журналу не понять, что мешало.
  final String Function() _about;
  static String _nothing() => '';

  static const _log = AppLog('Sense'), _window = 180, _pause = 100000, _quiet = Duration(minutes: 1);

  final _gaps = <int>[];
  int? _last;
  int _build = 0, _raster = 0, _screen = 0;
  DateTime? _toldAt;

  void start() => SchedulerBinding.instance.addTimingsCallback(_receive);
  void stop() => SchedulerBinding.instance.removeTimingsCallback(_receive);

  void _receive(List<FrameTiming> timings) {
    for (final one in timings) {
      final news = add(
        at: one.timestampInMicroseconds(FramePhase.vsyncStart),
        build: one.buildDuration.inMicroseconds,
        raster: one.rasterDuration.inMicroseconds,
        now: DateTime.now(),
      );
      if (news != null) _log.notice('[frames] $news${_about()}');
    }
  }

  /// Возвращает запись для журнала, если есть о чём сказать. Время в микросекундах.
  String? add({required int at, required int build, required int raster, required DateTime now}) {
    final last = _last;
    _last = at;
    if (last == null || at <= last || at - last > _pause) {
      _clear();
      return null;
    }
    _gaps.add(at - last);
    _build += build;
    _raster += raster;
    if (_gaps.length < _window) return null;
    _gaps.sort();
    // Самые короткие промежутки показывают, на что способен экран, средний — что вышло.
    final screen = (1e6 / _gaps[_window ~/ 10]).round(), rate = (1e6 * _window / _gaps.reduce((a, b) => a + b)).round();
    final cost = 'сборка ${_millis(_build)} мс, отрисовка ${_millis(_raster)} мс';
    _clear();
    final isOther = (screen - _screen).abs() > 8, isSlow = rate < screen * 0.9;
    final isTold = _toldAt != null && now.difference(_toldAt!) < _quiet;
    if (!isOther && (!isSlow || isTold)) return null;
    _screen = screen;
    _toldAt = now;
    return 'экран $screen Гц, интерфейс $rate к/с: $cost';
  }

  static String _millis(int total) => (total / _window / 1000).toStringAsFixed(1);

  void _clear() {
    _gaps.clear();
    _build = _raster = 0;
  }
}
