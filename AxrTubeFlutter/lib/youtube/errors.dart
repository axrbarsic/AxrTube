/// Почему YouTube не отдал ролик или вход.
sealed class TubeError implements Exception {
  const TubeError(this.message);
  final String message;

  @override
  String toString() => message;
}

class HttpFailure extends TubeError {
  const HttpFailure(this.status) : super('Сервер ответил кодом $status');
  final int status;
}

class BadAnswer extends TubeError {
  const BadAnswer() : super('Непонятный ответ сервера');
}

class Unavailable extends TubeError {
  const Unavailable(super.message);
}

/// YouTube требует войти или подтвердить, что это не бот.
class SignInRequired extends TubeError {
  const SignInRequired(super.message);
}
