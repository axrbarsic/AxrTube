import 'dart:math';

import '../core/saved_map.dart';
import '../youtube/errors.dart';
import 'helpers.dart';
import 'silence.dart';
import 'sound_download.dart';

/// Когда притормозить закачки: за робота YouTube принимает именно частые запросы адресов.
class DownloadPace {
  DownloadPace({DateTime Function()? now, this._memory}) : _now = now ?? DateTime.now {
    // Перезапуск приложения запрета не снимает.
    final memory = _memory;
    if (memory == null) return;
    _mine = Silence.read({for (final key in memory.keys) key: memory[key]});
    if (memory['strikes'] case final int strikes) _strikes = strikes;
  }

  static const _gap = Duration(milliseconds: 1500), _again = Duration(minutes: 5), _suspicious = 4;

  /// Первые ролики подряд, дальше по одному в [_steady]: отказ приходит после нескольких десятков адресов за
  /// пару минут, а считает YouTube все телефоны дома вместе. Новинкам подряд достаётся меньше, чем человеку.
  static const _steady = Duration(seconds: 15), _freshBurst = 6, _burst = 12;

  final DateTime Function() _now;
  final SavedMap? _memory;
  Helpers helpers = const NoHelpers();
  Silence _mine = const Silence();
  int _strikes = 0, _inRow = 0;
  DateTime _next = DateTime(0), _spent = DateTime(0);
  bool _isAsked = false;

  static const _together = 3;

  /// Человек сам попросил ролик или нажал «Повторить»: даже в тишину можно спросить YouTube один раз.
  void asked() => _isAsked = true;

  /// Загрузка началась: разрешение на неё потрачено, сколько бы роликов ни просили разом.
  void started() => _isAsked = false;

  /// Сколько загрузок может идти вместе с новой. Просьбе человека всегда есть место сверх новинок, но после
  /// отказа молчит вся очередь: сотня роликов, спрошенных по одному, только продлевает запрет.
  int limit({required bool isFresh, required bool isFree}) {
    if (quiet != null) return _isAsked ? 1 : 0;
    if (!isFree || _strikes > 0) return 1;
    return isFresh ? _together : _together + 1;
  }

  /// Свой опыт: им делимся с соседями.
  Silence get mine => _mine;

  /// До какого времени YouTube просил подождать нас или соседний телефон.
  DateTime? get quietUntil => Silence.longest([_mine, ...helpers.silences], _now());

  /// Сколько ещё молчать; `null` — можно качать.
  Duration? get quiet => quietUntil?.difference(_now());

  /// Через сколько браться за неудавшееся.
  Duration get retryIn => quiet ?? _again;

  /// [isProbe]: ролик спросили уже после отказа, и YouTube ответил, значит, ждать больше незачем.
  /// Начатое раньше ничего о запрете не говорит: его адреса получены до него.
  void succeeded({bool isProbe = false}) {
    if (isProbe) _mine = Silence(okAt: _now());
    if (_strikes > 0 || isProbe) {
      _strikes = max(_strikes - 1, 0);
      _keep();
    }
    _inRow = 0;
  }

  void failed(Object error) {
    // Пропала связь или кончилось место: YouTube здесь ни при чём.
    if (isOffline(error) || error is NoSpace) return;
    // Подряд не даются разные ролики: дело уже не в них.
    if (_isRefusal(error) || ++_inRow >= _suspicious) _refused();
  }

  /// Десять минут тишины, потом двадцать, сорок… до двух часов.
  void _refused() {
    _inRow = 0;
    final now = _now();
    if (Silence.longest([_mine], now) != null) return;
    _strikes = min(_strikes + 1, 5);
    _mine = Silence(
      refusedAt: now,
      until: now.add(Duration(minutes: min(10 << _strikes - 1, 120))),
      okAt: _mine.okAt,
    );
    _keep();
  }

  void _keep() => _memory?.addAll({..._mine.toMap(), 'strikes': _strikes == 0 ? null : _strikes});

  /// Через сколько можно спросить следующий адрес. Телефоны одного дома делят темп поровну.
  Duration turn({bool isFresh = false}) {
    final now = _now(), soon = _next.isAfter(now) ? _next : now, sharers = helpers.sharers;
    if (_spent.isBefore(now)) _spent = now;
    final pause = _steady * sharers, burst = (isFresh ? _freshBurst : _burst) ~/ sharers;
    final steady = _spent.subtract(pause * (burst - 1)), isSoon = !steady.isAfter(soon);
    if (isSoon) _next = soon.add(_gap);
    _spent = _spent.add(pause);
    return (isSoon ? soon : steady).difference(now);
  }

  static bool _isRefusal(Object error) => error is Suspected || error is HttpFailure && error.status == 429;
}
