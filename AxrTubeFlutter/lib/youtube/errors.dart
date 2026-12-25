import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Связь пропала или сервер молчит: вопрос стоит повторить.
bool isOffline(Object error) =>
    error is http.ClientException || error is SocketException || error is TlsException || error is TimeoutException;

/// Причина словами для экрана.
String reasonOf(Object error) => isOffline(error) ? 'Нет связи. Проверьте интернет и повторите.' : '$error';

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
