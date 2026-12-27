import 'dart:ui';

import 'package:flutter/scheduler.dart';

import '../journal/journal.dart';
import 'jerk_sense.dart';

/// Следит за плавностью самого интерфейса: сколько кадров даёт экран и сколько из них приложение успевает
/// показать. Считает только сплошное движение: в покое кадров и не должно быть.
class FrameSense {
  FrameSense([this._about = _nothing]);

  /// Чем ещё занят телефон: без этого по журналу не понять, что мешало.
  final String Function() _about;
  static String _nothing() => '';

  static const _log = AppLog('Sense'), _window = 180, _pause = 100000, _quiet = Duration(minutes: 1);

  final _jerks = JerkSense();
  final _gaps = <int>[];
  int? _last;
  int _wait = 0, _build = 0, _raster = 0, _screen = 0;
  DateTime? _toldAt;

  void start() => SchedulerBinding.instance.addTimingsCallback(_receive);
  void stop() => SchedulerBinding.instance.removeTimingsCallback(_receive);

  void _receive(List<FrameTiming> timings) {
    for (final one in timings) {
      final cost = (
        wait: one.vsyncOverhead.inMicroseconds,
        build: one.buildDuration.inMicroseconds,
        raster: one.rasterDuration.inMicroseconds,
      );
      _jerks.add(cost);
      final news = add(at: one.timestampInMicroseconds(FramePhase.vsyncStart), cost: cost, now: DateTime.now());
      if (news != null) _log.notice('[frames] $news${_about()}');
    }
  }

  /// Раз в секунду. [scene] рассказывает, что было на экране; спрашивают только о случившемся рывке.
  void check({required bool isBusy, required String Function() scene}) {
    final news = _jerks.tell(isBusy: isBusy);
    if (news != null) _log.notice('[jerk] $news | ${isBusy ? 'листают, ' : ''}${scene()}${_about()}');
  }

  void sleep() {
    _jerks.sleep();
    _last = null;
    _clear();
  }

  /// Возвращает запись для журнала, если есть о чём сказать. Время в микросекундах.
  String? add({required int at, required FrameCost cost, required DateTime now}) {
    final last = _last;
    _last = at;
    if (last == null || at <= last || at - last > _pause) {
      _clear();
      return null;
    }
    _gaps.add(at - last);
    _wait += cost.wait;
    _build += cost.build;
    _raster += cost.raster;
    if (_gaps.length < _window) return null;
    _gaps.sort();
    // Самые короткие промежутки показывают, на что способен экран, средний — что вышло.
    final screen = (1e6 / _gaps[_window ~/ 10]).round(), rate = (1e6 * _window / _gaps.reduce((a, b) => a + b)).round();
    final spent = 'ожидание ${_millis(_wait)} мс, сборка ${_millis(_build)} мс, отрисовка ${_millis(_raster)} мс';
    _clear();
    final isOther = (screen - _screen).abs() > 8, isSlow = rate < screen * 0.9;
    final isTold = _toldAt != null && now.difference(_toldAt!) < _quiet;
    if (!isOther && (!isSlow || isTold)) return null;
    _screen = screen;
    _toldAt = now;
    return 'экран $screen Гц, интерфейс $rate к/с: $spent';
  }

  static String _millis(int total) => (total / _window / 1000).toStringAsFixed(1);

  void _clear() {
    _gaps.clear();
    _wait = _build = _raster = 0;
  }
}
