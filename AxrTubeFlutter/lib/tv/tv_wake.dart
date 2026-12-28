import '../journal/journal.dart';

/// Просьба телевизору любой дорогой; `null` — не отозвался.
typedef SendTv = Future<Object?> Function(Object? order);

/// AxrTube на телевизоре закрыт, и вместо него отвечает сторож: просит открыть приложение, ждёт его и повторяет просьбу.
class TvWake {
  TvWake(this._send, {this.every = const Duration(milliseconds: 700), this.patience = const Duration(seconds: 30)});

  static const _log = AppLog('TV');

  /// Ради этого стоит открывать приложение. Пауза или «стоп» спящему телевизору ни к чему.
  static const _worth = {'take', 'open', 'film', 'net', 'door', 'play'};

  final SendTv _send;
  final Duration every, patience;
  Future<bool>? _waking;
  int _stops = 0;

  static bool isAsleep(Object? answer) => answer is Map && answer['asleep'] == true;

  Future<Object?> tell(Object? order) async {
    final what = order is Map ? order['do'] : null;
    if (what == 'stop') _stops++;
    final stops = _stops, answer = await _send(order);
    if (!isAsleep(answer)) return answer;
    // Пока телевизор просыпается, телефон показывает загрузку.
    if (!_worth.contains(what)) return _waking == null ? answer : {...answer! as Map, 'loading': true};
    final isAwake = await (_waking ??= _wake().whenComplete(() => _waking = null));
    // Пока телевизор просыпался, человек передумал.
    return !isAwake || stops != _stops ? null : _send(order);
  }

  Future<bool> _wake() async {
    _log.notice('[tv] AxrTube на телевизоре закрыт, открываю');
    final since = Stopwatch()..start();
    await _send(const {'do': 'wake'});
    while (since.elapsed < patience) {
      await Future<void>.delayed(every);
      final answer = await _send(const {'do': 'look'});
      if (answer == null || isAsleep(answer)) continue;
      _log.notice('[tv] AxrTube на телевизоре открылся за ${since.elapsedMilliseconds} мс');
      return true;
    }
    _log.notice('[tv] AxrTube на телевизоре не открылся');
    return false;
  }
}
