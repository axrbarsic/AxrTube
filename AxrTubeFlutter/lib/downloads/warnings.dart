import '../core/saved_map.dart';
import '../look/toast.dart';
import 'sound_library.dart';

/// Помехи загрузкам, о которых стоит сказать. Об одной и той же говорит не чаще положенного, и после перезапуска тоже.
class DownloadWarnings {
  DownloadWarnings(this._library, this._memory, this._toasts, {DateTime Function()? now}) : _now = now ?? DateTime.now {
    _library.addListener(_look);
  }

  final SoundLibrary _library;
  final SavedMap _memory;
  final Toasts _toasts;
  final DateTime Function() _now;

  void _look() {
    final space = _library.problems.values.where((reason) => reason.startsWith('Мало места')).firstOrNull;
    if (space != null) _say('space', const Duration(minutes: 30), space);
    final failing = _library.failing;
    if (failing > 0) {
      _say('failing', const Duration(hours: 3), 'Не получается скачать роликов: $failing. Попробую ещё раз позже');
    }
  }

  void newsPaused() =>
      _say('news', const Duration(days: 1), 'На телефоне меньше 5 ГБ свободно: новинки подписок пока не скачиваются');

  void _say(String key, Duration pause, String text) {
    final now = _now().millisecondsSinceEpoch;
    if (_memory['warned.$key'] case final int last when now - last < pause.inMilliseconds) return;
    _memory['warned.$key'] = now;
    _toasts.show(text);
  }
}
