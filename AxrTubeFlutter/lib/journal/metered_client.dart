import 'dart:async';

import 'package:http/http.dart' as http;

import '../sense/touch_sense.dart';
import 'journal.dart';

/// Единственный выход в сеть: считает принятые байты и записывает в журнал отказы и долгие ответы.
class MeteredClient extends http.BaseClient {
  MeteredClient(this._inner);

  static const _log = AppLog('Traffic'), _slow = Duration(seconds: 10);

  final http.Client _inner;

  /// Кто показывает расход.
  void Function(int bytes)? onBytes;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    TouchSense.acted();
    final clock = Stopwatch()..start(), server = _server(request.url);
    try {
      final answer = await _inner.send(request);
      if (verdict(server, code: answer.statusCode, spent: clock.elapsed) case final text?) {
        // Нет обложки в таком размере — обычное дело.
        answer.statusCode >= 400 && !server.endsWith('ytimg.com') ? _log.error(text) : _log.notice(text);
      }
      return http.StreamedResponse(
        answer.stream.map((piece) {
          onBytes?.call(piece.length);
          return piece;
        }),
        answer.statusCode,
        contentLength: answer.contentLength,
        request: answer.request,
        headers: answer.headers,
        isRedirect: answer.isRedirect,
        persistentConnection: answer.persistentConnection,
        reasonPhrase: answer.reasonPhrase,
      );
    } on Exception catch (error) {
      _log.notice('$server: $error');
      rethrow;
    }
  }

  static String? verdict(String server, {required int code, required Duration spent}) {
    // Так SponsorBlock отвечает о роликах без вставок.
    if (code == 404 && server == 'ajay.app') return null;
    // Так Google отвечает, пока человек ещё не ввёл код входа.
    if (code == 428) return null;
    if (code >= 400) return '$server: ответ $code';
    return spent >= _slow ? '$server: ответ через ${spent.inSeconds} с' : null;
  }

  /// Без имени узла: у каждого куска потока оно своё, и одинаковые отказы не складывались бы.
  static String _server(Uri link) {
    final parts = link.host.split('.');
    final site = parts.skip(parts.length > 2 ? parts.length - 2 : 0).join('.');
    // У самого YouTube важно, какой именно запрос отклонён: плеер, текст или отметка.
    final request = link.pathSegments.lastOrNull ?? '';
    return site == 'youtube.com' && request.isNotEmpty ? '$site/$request' : site;
  }

  @override
  void close() => _inner.close();
}
