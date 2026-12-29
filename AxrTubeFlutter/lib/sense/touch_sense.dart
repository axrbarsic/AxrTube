import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../journal/journal.dart';
import 'screen_sense.dart';
import 'screen_view.dart';

/// Замечает кнопки, которые не отвечают: нажали, а на экране ничего не изменилось и телефон ничего не сделал.
/// Первый раз — просто запись, повторное нажатие туда же значит, что человек ждал ответа и не дождался.
class TouchSense {
  static const _log = AppLog('Sense'), _answer = Duration(milliseconds: 1500), _again = Duration(seconds: 20);

  /// Сколько раз приложение что-то сделало: спросило сеть, скомандовало плееру.
  static int _deeds = 0;
  static void acted() => _deeds++;

  final _silent = <String, DateTime>{};
  final _told = <String>{};

  /// Двойным касанием перематывают, поэтому два и даже четыре — ещё не беда.
  static const _nervous = 5, _quick = Duration(milliseconds: 500);
  (Offset, Duration)? _last;
  int _quickTaps = 0;
  Offset? _down;
  Duration _downAt = Duration.zero;
  int _deedsBefore = 0;
  ScreenView? _before;
  Timer? _timer;

  Iterable<String> get told => _told;

  /// Нажатия без видимого ответа.
  Iterable<String> get silent => _silent.keys;

  void start() => GestureBinding.instance.pointerRouter.addGlobalRoute(_feel);

  void stop() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_feel);
    _timer?.cancel();
  }

  void _feel(PointerEvent event) {
    if (event is PointerDownEvent) {
      _timer?.cancel();
      _down = event.position;
      _downAt = event.timeStamp;
      _deedsBefore = _deeds;
      _before = null;
    }
    if (event is! PointerUpEvent) return;
    final down = _down;
    _down = null;
    // Сдвиг — прокрутка, долгое нажатие открывает меню.
    if (down == null || (event.position - down).distance > kTouchSlop) return;
    if (event.timeStamp - _downAt > kLongPressTimeout) return;
    _countNervous(event);
    final before = _before = ScreenSense.look(), name = before == null ? null : _nameAt(event.position, before);
    if (name == null) return;
    _timer = Timer(_answer, () => _judge(name));
  }

  /// Много быстрых касаний одного места: так жмут, когда приложение не отвечает.
  void _countNervous(PointerUpEvent event) {
    final last = _last;
    final isSame = last != null && event.timeStamp - last.$2 < _quick && (event.position - last.$1).distance < 30;
    _last = (event.position, event.timeStamp);
    _quickTaps = isSame ? _quickTaps + 1 : 1;
    if (_quickTaps != _nervous) return;
    _log.error('[touch] нажимают много раз подряд | ${ScreenSense.look()?.title}');
  }

  void _judge(String name) {
    final before = _before, after = ScreenSense.look();
    if (before == null || after == null || before.print != after.print || _deeds != _deedsBefore) return;
    final now = DateTime.now(), last = _silent[name];
    _silent[name] = now;
    if (last == null || now.difference(last) > _again) return _log.notice('[touch] без видимого ответа: $name');
    if (_told.add(name)) _log.error('[touch] кнопка не отвечает, нажали ещё раз | $name, на экране ${after.title}');
  }

  /// Отзывается ли это на нажатие.
  static bool canPress(RenderObject target) => switch (target) {
    RenderSemanticsGestureHandler() => target.onTap != null,
    RenderSemanticsAnnotations() => target.properties.onTap != null && target.properties.enabled != false,
    _ => false,
  };

  /// Имя того, на что нажали; `null`, если там нечего нажимать.
  static String? _nameAt(Offset point, ScreenView view) {
    final result = HitTestResult(), binding = WidgetsBinding.instance;
    binding.hitTestInView(result, point, binding.platformDispatcher.views.first.viewId);
    String? label;
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderSemanticsAnnotations) label ??= target.properties.label ?? target.properties.tooltip;
      if (target is! RenderBox || !canPress(target)) continue;
      final place = target.localToGlobal(Offset.zero) & target.size;
      // Касание целого экрана — жест, а не кнопка.
      if (place.height > 300) return null;
      final text = label ?? view.texts.where((seen) => place.contains(seen.place.center)).firstOrNull?.text;
      return '«${text ?? 'без имени'}» (${place.center.dx.round()}, ${place.center.dy.round()})';
    }
    return null;
  }
}
