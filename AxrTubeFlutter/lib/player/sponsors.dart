import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/json.dart';

/// Рекламная вставка внутри ролика.
typedef Sponsor = ({Duration start, Duration end});

/// Вставки по данным SponsorBlock. Сервис видит только начало отпечатка, а не сам ролик.
class Sponsors {
  const Sponsors(this._http, this._sha256);

  static const _categories = ['sponsor', 'selfpromo', 'interaction'];

  final http.Client _http;
  final Future<String> Function(String text) _sha256;

  Future<List<Sponsor>> of(String videoId) async {
    try {
      final hash = (await _sha256(videoId)).substring(0, 4);
      final link = Uri.https('sponsor.ajay.app', '/api/skipSegments/$hash', {'categories': jsonEncode(_categories)});
      final answer = await _http.get(link).timeout(const Duration(seconds: 10));
      return answer.statusCode == 200 ? read(utf8.decode(answer.bodyBytes), videoId) : const [];
    } on Exception {
      return const []; // без вставок ролик всё равно играет
    }
  }

  static List<Sponsor> read(String body, String videoId) {
    final videos = Json(jsonDecode(body)).list.where((video) => video['videoID'].string == videoId);
    Duration time(Json seconds) => Duration(milliseconds: ((seconds.number ?? 0) * 1000).round());
    return [
      for (final part in videos.expand((video) => video['segments'].list))
        if (part['segment'].list case [final start, final end] when time(end) > time(start))
          (start: time(start), end: time(end)),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }
}
