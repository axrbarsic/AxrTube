import 'dart:convert';

import '../core/json.dart';
import '../youtube/client_profile.dart';
import '../youtube/errors.dart';
import '../youtube/innertube.dart';
import 'feed_reader.dart';
import 'video.dart';

/// Главная, подписки, история, похожие и поиск.
class Feeds {
  const Feeds(this._tube);

  final InnerTube _tube;

  /// Без входа YouTube отдаёт пустую Главную.
  Future<VideoPage> home({String? after}) => _personal('FEwhat_to_watch', after);
  Future<VideoPage> subscriptions({String? after}) => _personal('FEsubscriptions', after);
  Future<VideoPage> history({String? after}) => _personal('FEhistory', after);
  Future<VideoPage> watchLater({String? after}) => _personal('VLWL', after);

  /// Личное открывает телевизионный клиент: вход по коду действует только для него.
  Future<VideoPage> _personal(String id, String? after) async {
    final account = await _tube.token();
    if (account == null) throw const SignInRequired('Войдите в аккаунт, чтобы увидеть эту ленту');
    final body = after == null ? {'browseId': id} : {'continuation': after};
    return FeedReader.page(await _tube.send('browse', ClientProfile.tv, body, account: account));
  }

  Future<VideoPage> search(String query, {String? after}) async {
    final body = after == null ? {'query': query} : {'continuation': after};
    return FeedReader.page(await _tube.send('search', ClientProfile.search, body));
  }

  /// Что посмотреть после ролика.
  Future<VideoPage> related(String videoId) async {
    final answer = await _tube.send('next', ClientProfile.search, {'videoId': videoId});
    final page = FeedReader.page(answer.at(['contents', 'twoColumnWatchNextResults', 'secondaryResults']));
    return VideoPage([...page.videos.where((video) => video.id != videoId)], next: page.next);
  }

  Future<List<String>> suggestions(String text) async {
    // Без `oe` ответ приходит в старой кодировке, и русские подсказки не читаются.
    final link = Uri.https('suggestqueries-clients6.youtube.com', '/complete/search', {
      'client': 'youtube', 'ds': 'yt', 'oe': 'utf-8', 'hl': 'ru', 'gl': 'RU', 'q': text, //
    });
    return readSuggestions(await _tube.page(link) ?? '');
  }

  /// Ответ — вызов функции, внутри которого `[запрос, [[подсказка, …], …]]`.
  static List<String> readSuggestions(String answer) {
    final start = answer.indexOf('['), end = answer.lastIndexOf(']');
    if (start < 0 || end < start) return const [];
    try {
      final parts = Json(jsonDecode(answer.substring(start, end + 1))).list;
      if (parts.length < 2) return const [];
      return [for (final item in parts[1].list) ?item.list.firstOrNull?.string];
    } on FormatException {
      return const [];
    }
  }
}
