import 'dart:async';

/// Пока палец листает экран, всё остальное уступает ему телефон: закачка сбавляет ход, а записи на диск и новые
/// закачки ждут паузы. Ждут недолго: и при бесконечной прокрутке ничто не останавливается насовсем.
/// Слушатели узнают о начале и о конце прокрутки.
class Calm {
  Calm({this._onFail});

  /// Кому сказать, что отложенное дело сорвалось: просивший о нём уже не ждёт.
  final void Function(Object error)? _onFail;

  /// Столько тишины значит, что листать перестали.
  static const _rest = Duration(milliseconds: 250);

  /// Дольше этого отложенное дело не ждёт.
  static const patience = Duration(seconds: 3);

  final _jobs = <Object, void Function()>{};
  final _listeners = <void Function()>[];
  Timer? _quiet, _limit;
  bool _isBusy = false;

  bool get isBusy => _isBusy;

  void addListener(void Function() listener) => _listeners.add(listener);
  void removeListener(void Function() listener) => _listeners.remove(listener);

  /// Экран только что сдвинули.
  void touch() {
    _quiet?.cancel();
    _quiet = Timer(_rest, () => follow(isBusy: false));
    follow(isBusy: true);
  }

  /// То же, но о начале и конце сообщает кто-то другой: например, поток экрана потоку закачки.
  void follow({required bool isBusy}) {
    if (_isBusy == isBusy) return;
    _isBusy = isBusy;
    for (final listener in [..._listeners]) {
      listener();
    }
    if (!isBusy) flush();
  }

  /// Сделать сейчас, а если листают, то после. Несколько просьб с одним [key] превращаются в одну, последнюю.
  void later(Object key, void Function() job) {
    if (!_isBusy) return job();
    _jobs[key] = job;
    _limit ??= Timer(patience, flush);
  }

  /// Ждёт паузы, но не дольше [patience].
  Future<void> rest() async {
    if (!_isBusy) return;
    final done = Completer<void>();
    later(done, done.complete);
    await done.future;
  }

  /// Всё отложенное сразу: пауза наступила или приложение сворачивают.
  void flush() {
    _limit?.cancel();
    _limit = null;
    final jobs = [..._jobs.values];
    _jobs.clear();
    for (final job in jobs) {
      try {
        job();
      } on Object catch (error) {
        _onFail?.call(error);
      }
    }
  }

  void dispose() {
    _quiet?.cancel();
    flush();
    _listeners.clear();
  }
}
