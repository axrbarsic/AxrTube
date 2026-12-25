import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const titles = [
  'Как устроен синтезатор: от генератора до фильтра',
  'Ночной джаз для работы',
  'Большой разговор о космосе с астрофизиком',
  'Почему море солёное',
  'История одного моста',
  'Как варят сыр в горах',
];

/// Одни и те же ответы получают и эти тесты, и образец на Swift (`Tools/twin`).
final _answers = jsonDecode(File('../contracts/tube.json').readAsStringSync()) as Map<String, Object?>;

/// Звук не приходит, пока это включено.
var holdsSound = false;

/// YouTube на столе: отвечает карточками, плеером и субтитрами.
final fakeTube = MockClient((request) async {
  http.Response json(Object body) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
  // Картинок на столе нет: их проверяет `pictures_test.dart`.
  if (request.url.host case 'axr.test' || 'i.ytimg.com') return http.Response('', 404);
  final path = request.url.path;
  if (_answers[path] != null) {
    final asked = request.body.isEmpty ? const <String, Object?>{} : jsonDecode(request.body) as Map<String, Object?>;
    // Свой ответ на особый запрос: «адрес слова запроса».
    final known = _answers['$path ${asked['query']}'] ?? _answers[path], id = asked['videoId'];
    return json(jsonDecode(jsonEncode(known).replaceAll(r'$id', '$id')) as Object);
  }
  switch (request.url.path) {
    case '/captions':
      String time(int second) => '00:${'${second ~/ 60}'.padLeft(2, '0')}:${'${second % 60}'.padLeft(2, '0')}.000';
      return http.Response.bytes(
        utf8.encode(
          'WEBVTT\n\n${[for (var line = 0; line < 60; line++) '${time(line * 4)} --> ${time(line * 4 + 4)}\nРеплика номер $line о том, как звучит ночь'].join('\n\n')}',
        ),
        200,
      );
    case '/videoplayback':
      if (holdsSound) return Completer<http.Response>().future;
      // Звук просят кусками; длина названа в адресе, как у настоящего.
      final size = int.parse(request.url.queryParameters['clen'] ?? '9');
      final asked =
          (request.url.queryParameters['range'] ?? (request.headers['range'] ?? '').replaceFirst('bytes=', ''))
              .split('-')
              .map(int.tryParse);
      final first = asked.first ?? 0, last = (asked.last ?? size - 1).clamp(first, size - 1);
      return http.Response.bytes(
        List.filled(last - first + 1, 0),
        206,
        headers: {'content-range': 'bytes $first-$last/$size'},
      );
    case '/complete/search':
      return http.Response.bytes(utf8.encode('f(["дж",[["джаз"],["джазовая гитара"]]])'), 200);
  }
  return http.Response('', 206);
});
