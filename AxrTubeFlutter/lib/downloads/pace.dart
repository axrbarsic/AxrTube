import 'dart:math';

import '../youtube/errors.dart';
import 'sound_download.dart';

/// Когда притормозить закачки: за робота YouTube принимает именно частые запросы адресов.
class DownloadPace {
  DownloadPace({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const _gap = Duration(milliseconds: 1500), _again = Duration(minutes: 5), _suspicious = 4;

  final DateTime Function() _now;
  DateTime? _quietUntil;
  int _strikes = 0, _inRow = 0;
  DateTime _next = DateTime(0);
  bool _isAsked = false;

  static const _together = 3;

  /// Человек сам попросил ролик или нажал «Повторить»: даже в тишину можно спросить YouTube один раз.
  void asked() => _isAsked = true;

  /// Загрузка началась: разрешение на неё потрачено, сколько бы роликов ни просили разом.
  void started() => _isAsked = false;

  /// Сколько загрузок может идти вместе с новой. Просьбе человека всегда есть место сверх новинок, но после
  /// отказа молчит вся очередь: сотня роликов, спрошенных по одному, только продлевает запрет.
  int limit({required bool isFresh, required bool isFree}) {
    if (quiet != null) return _isAsked && !isFresh ? 1 : 0;
    if (!isFree || _strikes > 0) return 1;
    return isFresh ? _together : _together + 1;
  }

  /// Сколько ещё молчать; `null` — можно качать.
  Duration? get quiet {
    final left = _quietUntil?.difference(_now());
    return left == null || left <= Duration.zero ? null : left;
  }

  /// Через сколько браться за неудавшееся.
  Duration get retryIn => quiet ?? _again;

  /// [isProbe]: ролик спросили уже после отказа, и YouTube ответил, значит, ждать больше незачем.
  /// Начатое раньше ничего о запрете не говорит: его адреса получены до него.
  void succeeded({bool isProbe = false}) {
    if (isProbe) _quietUntil = null;
    _strikes = max(_strikes - 1, 0);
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
    if (quiet != null) return;
    _strikes = min(_strikes + 1, 5);
    _quietUntil = _now().add(Duration(minutes: min(10 << _strikes - 1, 120)));
  }

  /// Через сколько можно спросить следующий адрес.
  Duration turn() {
    final now = _now(), at = _next.isAfter(now) ? _next : now;
    _next = at.add(_gap);
    return at.difference(now);
  }

  static bool _isRefusal(Object error) => error is Suspected || error is HttpFailure && error.status == 429;
}
