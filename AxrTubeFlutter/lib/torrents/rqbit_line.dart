import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../core/json.dart';
import '../journal/journal.dart';
import '../youtube/errors.dart';

/// Разговор с движком rqbit на этом же устройстве. Пароль каждый запуск новый.
class RqbitLine {
  static const _log = AppLog('Torrents');
  static const patience = Duration(seconds: 20);

  final _client = HttpClient();
  late final String pass = () {
    final chance = Random.secure();
    return [for (var part = 0; part < 4; part++) chance.nextInt(1 << 32).toRadixString(16)].join();
  }();
  late final _header = 'Basic ${base64Encode(utf8.encode('axr:$pass'))}';
  int port = 0;

  /// Порт прежний: плеер, который читал фильм до перезапуска, найдёт его там же.
  Future<void> findPort() async {
    if (port != 0) return;
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    port = free.port;
    await free.close();
  }

  Uri link(String path, [Map<String, String>? query]) =>
      Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path, queryParameters: query);

  Future<Json> ask(
    String method,
    Uri link, {
    List<int>? body,
    bool isJson = false,
    bool isQuiet = false,
    Duration patience = patience,
  }) async {
    Future<Json> send() async {
      final request = await _client.openUrl(method, link);
      request.headers.set(HttpHeaders.authorizationHeader, _header);
      if (isJson) request.headers.contentType = ContentType.json;
      if (body != null) {
        request.contentLength = body.length;
        request.add(body);
      }
      final answer = await request.close(), text = await utf8.decodeStream(answer);
      if (answer.statusCode != HttpStatus.ok) {
        if (!isQuiet) _log.error('${link.path}: ${answer.statusCode}');
        throw const Unavailable('Эту раздачу открыть не удалось');
      }
      return Json(text.isEmpty ? null : jsonDecode(text));
    }

    return send().timeout(
      patience,
      onTimeout: () => throw const Unavailable('Раздачу никто не отдаёт. Попробуйте другую'),
    );
  }

  void close() => _client.close(force: true);
}
