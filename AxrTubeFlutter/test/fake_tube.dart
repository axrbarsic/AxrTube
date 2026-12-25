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

/// YouTube на столе: отвечает карточками, плеером и субтитрами.
final fakeTube = MockClient((request) async {
  http.Response json(Object body) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
  final known = _answers[request.url.path];
  if (known != null) {
    final id = request.body.isEmpty ? null : (jsonDecode(request.body) as Map)['videoId'];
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
    case '/complete/search':
      return http.Response.bytes(utf8.encode('f(["дж",[["джаз"],["джазовая гитара"]]])'), 200);
  }
  return http.Response('', 206);
});
