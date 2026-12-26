import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/json.dart';
import '../youtube/errors.dart';
import '../youtube/retry.dart';

/// Что делать со вставкой.
enum SponsorAction {
  skip('Пропускать'),
  offer('Предлагать'),
  nothing('Не трогать');

  const SponsorAction(this.title);
  final String title;
}

/// Виды вставок SponsorBlock: имя у сервиса, название, цвет и обычное действие.
enum SponsorKind {
  sponsor('sponsor', 'Реклама', 0xFF00D400, SponsorAction.skip),
  selfPromo('selfpromo', 'Самореклама', 0xFFFFFF00, SponsorAction.skip),
  interaction('interaction', 'Просьба подписаться', 0xFFCC00FF),
  intro('intro', 'Заставка', 0xFF00FFFF),
  outro('outro', 'Концовка', 0xFF0202ED, SponsorAction.nothing),
  preview('preview', 'Анонс', 0xFF008FD6),
  filler('filler', 'Отступление', 0xFF7300AB, SponsorAction.nothing),
  music('music_offtopic', 'Не музыка', 0xFFFF9900),
  highlight('poi_highlight', 'Главный момент', 0xFFFF1684, SponsorAction.nothing);

  const SponsorKind(this.code, this.title, this.color, [this.usual = SponsorAction.offer]);
  final String code, title;
  final int color;
  final SponsorAction usual;
}

/// Вставка внутри ролика.
typedef Sponsor = ({Duration start, Duration end, SponsorKind kind});

/// Вставки по данным SponsorBlock. Сервис видит только начало отпечатка, а не сам ролик.
class Sponsors {
  const Sponsors(this._http, this._sha256);

  final http.Client _http;
  final Future<String> Function(String text) _sha256;

  Future<List<Sponsor>> of(String videoId, Set<SponsorKind> kinds) async {
    if (kinds.isEmpty) return const [];
    try {
      final hash = (await _sha256(videoId)).substring(0, 4);
      final link = Uri.https('sponsor.ajay.app', '/api/skipSegments/$hash', {
        'categories': jsonEncode([for (final kind in kinds) kind.code]),
      });
      final answer = await Retry.run('вставки', () async {
        final answer = await _http.get(link).timeout(const Duration(seconds: 10));
        // 404 — обычный ответ «для этого ролика отметок нет».
        return answer.statusCode >= 500 ? throw HttpFailure(answer.statusCode) : answer;
      }, attempts: 2);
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
          if (SponsorKind.values.where((kind) => kind.code == part['category'].string).firstOrNull case final kind?)
            (start: time(start), end: time(end), kind: kind),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }
}
