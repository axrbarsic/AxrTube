import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';

import '../app/version.dart';
import '../core/device.dart';
import '../core/saved_map.dart';
import 'journal.dart';

/// Следит за здоровьем приложения и пишет в журнал: сбои, замирания экрана, нехватку памяти.
class AppWatch with WidgetsBindingObserver {
  AppWatch(this._device, this._memory);

  static const _log = AppLog('App'), _beat = Duration(seconds: 1), _hang = Duration(seconds: 3);

  final Device _device;
  final SavedMap _memory;
  Timer? _pulse;
  DateTime _last = DateTime.now();

  Future<void> start() async {
    final before = FlutterError.onError;
    FlutterError.onError = (details) {
      _log.error('[сбой] ${details.exceptionAsString()}\n${_top(details.stack)}');
      before?.call(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      _log.error('[сбой] $error\n${_top(stack)}');
      return true;
    };
    WidgetsBinding.instance.addObserver(this);
    _setPulse(isOn: true);
    await _reportExits();
    await _reportFarewells();
    _log.notice('[launch] версия $appVersion, ${await _space()}');
  }

  /// Чем кончились прошлые запуски, знает только система: она же хранит след сбоя.
  Future<void> _reportExits() async {
    final seen = switch (_memory['exitsSeen']) {
      final int at => at,
      _ => 0,
    };
    for (final exit in await _device.exits(after: seen)) {
      _memory['exitsSeen'] = exit.at;
      final at = DateTime.fromMillisecondsSinceEpoch(exit.at).toUtc().toIso8601String();
      _log.error('[launch] Прошлый запуск оборвался в $at: ${exit.reason}');
    }
  }

  /// Как приложение закрывали в прошлый раз и замолчал ли при этом звук.
  Future<void> _reportFarewells() async {
    for (final line in await _device.farewells()) {
      final gap = line.indexOf(' '), at = int.tryParse(gap < 0 ? '' : line.substring(0, gap));
      if (at == null) continue;
      final time = DateTime.fromMillisecondsSinceEpoch(at).toUtc().toIso8601String();
      // Ошибкой помечено нарочно: только ошибки попадают в короткую выдержку для сообщения.
      _log.error('[close] $time ${line.substring(gap + 1)}');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _log.notice('[phase] на экране');
      _setPulse(isOn: true);
    } else if (state == AppLifecycleState.paused) {
      _log.notice('[phase] ушло с экрана');
      _setPulse(isOn: false);
    }
  }

  /// При сворачивании система присылает то же самое всегда, это не нехватка памяти.
  @override
  void didHaveMemoryPressure() {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    _log.error('[memory] телефон просит освободить память');
  }

  /// Пока экран открыт, часы тикают раз в секунду: большой пропуск значит, что приложение не отвечало.
  void _setPulse({required bool isOn}) {
    _pulse?.cancel();
    _last = DateTime.now();
    if (!isOn) return;
    _pulse = Timer.periodic(_beat, (_) {
      final now = DateTime.now(), gap = now.difference(_last);
      _last = now;
      if (gap > _hang) _log.error('[hang] экран не отвечал ${(gap.inMilliseconds / 1000).toStringAsFixed(1)} с');
    });
  }

  Future<String> _space() async => 'свободно ${await _device.freeSpace() >> 20} МБ';

  static String _top(StackTrace? stack) => '$stack'.split('\n').take(8).join('\n');
}
