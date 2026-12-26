import '../journal/journal.dart';
import 'errors.dart';

/// Повторяет запрос при временных сбоях сети и перегрузке YouTube, каждый раз выжидая вдвое дольше.
/// Просьбу не частить (429) не повторяем: повторы её только продлевают.
abstract final class Retry {
  static const _attempts = 3;

  /// Первая пауза; тесты её убирают.
  static Duration pause = const Duration(seconds: 1);

  static Future<T> run<T>(String name, Future<T> Function() work, {int attempts = _attempts}) async {
    for (var attempt = 1, wait = pause; ; attempt++, wait *= 2) {
      try {
        return await work();
      } on Exception catch (error) {
        if (attempt >= attempts || !_isPassing(error)) rethrow;
        const AppLog('Retry').notice('$name: $error, попытка $attempt из $attempts');
      }
      await Future<void>.delayed(wait);
    }
  }

  static bool _isPassing(Exception error) =>
      isOffline(error) || error is HttpFailure && (error.status == 408 || error.status >= 500);
}
