import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../downloads/saved_sound.dart';
import 'beacon.dart';
import 'seal.dart';

/// Отвечает соседям: рассказывает о себе и отдаёт готовые ролики. Без верной подписи не говорит ничего.
class Lender {
  Lender(this._seal, {required this._about, required this._soundOf, required this._onVisit, this._onOrder});

  /// `/hello/порт`: обычный вопрос. `/news/порт`: у спросившего новости, его стоит спросить в ответ.
  static const hello = 'hello', news = 'news';

  /// Просьба телевизору: в отличие от прочего, приходит письмом.
  static const order = '/tv';
  static const _longest = 256 * 1024;

  final Seal _seal;
  final Object? Function() _about;
  final SavedSound? Function(String videoId) _soundOf;
  final void Function(Address from, {required bool hasNews}) _onVisit;

  /// Есть только у телевизора.
  final Future<Object?> Function(Object? order)? _onOrder;
  HttpServer? _server;

  Future<int> open() async {
    final server = _server = await _bind();
    server.listen((request) => unawaited(_answer(request)), onError: (_) {});
    return server.port;
  }

  /// Обе версии адресов: компьютер по кабелю телевизор иначе не слышит.
  static Future<HttpServer> _bind() async {
    try {
      return await HttpServer.bind(InternetAddress.anyIPv6, 0);
    } on SocketException {
      return HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
  }

  /// Гость со старым адресом виден через новый как `::ffff:адрес`.
  static String _plain(String host) => host.startsWith('::ffff:') ? host.substring(7) : host;

  Future<void> close() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _answer(HttpRequest request) async {
    final answer = request.response, path = request.uri.path, headers = request.headers;
    try {
      final at = headers.value(Seal.time), signed = headers.value(Seal.sign);
      if (request.method == 'POST' && path == order) {
        await _obey(request, at: at, signed: signed);
      } else if (request.method != 'GET' || !await _seal.isOurs('GET $path', '', at: at, signed: signed)) {
        answer.statusCode = HttpStatus.forbidden;
      } else if (request.uri.pathSegments case [final what && (hello || news), final port]) {
        final text = jsonEncode(_about());
        (await _seal.of(path, text)).forEach(answer.headers.set);
        answer.headers.contentType = ContentType.json;
        answer.write(text);
        final host = request.connectionInfo?.remoteAddress.address, number = int.tryParse(port);
        if (host != null && number != null) _onVisit((host: _plain(host), port: number), hasNews: what == news);
      } else {
        await _lend(request.uri.pathSegments, answer);
      }
    } on Exception {
      // Сосед ушёл на полуслове: это его дело.
    } finally {
      try {
        await answer.close();
      } on Exception {
        // Соединения уже нет.
      }
    }
  }

  Future<void> _obey(HttpRequest request, {required String? at, required String? signed}) async {
    final answer = request.response, onOrder = _onOrder;
    if (onOrder == null || request.contentLength < 0 || request.contentLength > _longest) {
      answer.statusCode = HttpStatus.notFound;
      return;
    }
    final body = await utf8.decodeStream(request);
    if (!await _seal.isOurs('POST $order', body, at: at, signed: signed)) {
      answer.statusCode = HttpStatus.forbidden;
      return;
    }
    final text = jsonEncode(await onOrder(jsonDecode(body)));
    (await _seal.of(order, text)).forEach(answer.headers.set);
    answer.headers.contentType = ContentType.json;
    answer.write(text);
  }

  /// Адрес называет ролик и часть, а не файл: дальше своей полки сосед не заглянет.
  Future<void> _lend(List<String> path, HttpResponse answer) async {
    final sound = path.length == 2 ? _soundOf(path.first) : null;
    final file = switch (path.lastOrNull) {
      'sound' => sound?.file,
      'film' => sound?.film,
      'captions' => sound?.captions,
      _ => null,
    };
    if (file == null || !file.existsSync()) {
      answer.statusCode = HttpStatus.notFound;
      return;
    }
    answer.headers.set('x-axr-type', file.path.split('.').last);
    answer.contentLength = file.lengthSync();
    await answer.addStream(file.openRead());
  }
}
