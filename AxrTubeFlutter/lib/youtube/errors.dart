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

/// YouTube принял нас за бота. Вход здесь не поможет, помогает новый код посетителя или время.
class Suspected extends TubeError {
  const Suspected() : super('YouTube проверяет, не бот ли это, и ролик пока не отдаёт. Повторите чуть позже.');

  static bool isMeant(String reason) =>
      RegExp("not a bot|automated |your ip|ip address|vpn|proxy").hasMatch(reason.toLowerCase());
}

/// YouTube просит не спрашивать так часто: до [until] молчим, иначе запрет только продлится.
class TooMany extends TubeError {
  TooMany(this.until)
    : super(
        'YouTube временно не отдаёт текст в эту сеть. Можно повторить после '
        '${'${until.hour}'.padLeft(2, '0')}:${'${until.minute}'.padLeft(2, '0')}.',
      );
  final DateTime until;

  Duration get wait {
    final left = until.difference(DateTime.now());
    return left.isNegative ? const Duration(seconds: 1) : left + const Duration(seconds: 1);
  }
}

/// YouTube требует войти.
class SignInRequired extends TubeError {
  const SignInRequired(super.message);
}
