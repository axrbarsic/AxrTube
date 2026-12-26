import 'dart:convert';

import '../core/json.dart';
import '../youtube/client_profile.dart';
import '../youtube/errors.dart';
import '../youtube/innertube.dart';
import '../youtube/retry.dart';
import 'feed_reader.dart';
import 'playlist_reader.dart';
import 'search_filter.dart';
import 'video.dart';

/// Темы Главной. «Все» — сама Главная, остальные — настоящие разделы YouTube.
enum HomeTopic {
  all('Все'),
  music('Музыка', page: 'FEmusic_home', words: 'music'),
  gaming('Видеоигры', page: 'FEgaming', words: 'gaming'),
  // Своей страницы у новостей нет.
  news('Новости', words: 'news today'),
  live('Трансляции', page: 'FElive_home', words: 'live stream'),
  sports('Спорт', page: 'FEsportsau', words: 'sports');

  const HomeTopic(this.title, {this.page, this.words = ''});
  final String title, words;
  final String? page;
}

/// Главная, подписки, история, плейлисты, похожие и поиск.
class Feeds {
  const Feeds(this._tube);

  /// Продолжение понимает только тот, кто его выдал, поэтому найденное поиском помечено.
  static const _foundBySearch = 'search:';

  /// Фильтр поиска «короче четырёх минут».
  static const _short = 'EgIYAQ==';

  final InnerTube _tube;

  /// Без входа отвечает сайт, со входом телевизионный клиент.
  Future<VideoPage> home({String? after}) async {
    final account = await _tube.token();
    final body = after == null ? {'browseId': 'FEwhat_to_watch'} : {'continuation': after};
    return FeedReader.page(
      await _tube.send('browse', account == null ? ClientProfile.web : ClientProfile.tv, body, account: account),
    );
  }

  Future<VideoPage> topic(HomeTopic topic, {String? after}) async {
    final page = topic.page;
    if (page == null) return topic == HomeTopic.all ? home(after: after) : search(topic.words, after: after);
    if (after != null && !after.startsWith(_foundBySearch)) return _site({'continuation': after});
    if (after == null) {
      try {
        final found = await _site({'browseId': page});
        if (found.videos.isNotEmpty) return found;
      } on Exception {
        // страницу не отдали: ищем по названию раздела
      }
    }
    final found = await search(topic.words, after: after?.substring(_foundBySearch.length));
    return VideoPage(found.videos, next: found.next == null ? null : '$_foundBySearch${found.next}');
  }

  Future<VideoPage> _site(Map<String, Object?> body) async =>
      FeedReader.page(await _tube.send('browse', ClientProfile.search, body));

  Future<VideoPage> subscriptions({String? after}) => _personal('FEsubscriptions', after);
  Future<VideoPage> history({String? after}) => _personal('FEhistory', after);

  /// Открытый плейлист видит и гость: ему отвечает сайт.
  Future<VideoPage> playlist(String id, {String? after}) => _first(after, () async {
    final isOwn = const {'WL', 'LL'}.contains(id) || await _tube.token() != null;
    return isOwn ? _personal('VL$id', after) : _site(after == null ? {'browseId': 'VL$id'} : {'continuation': after});
  });

  /// Первую страницу при сбое сети просим ещё раз; следующие повторяет сама лента.
  Future<VideoPage> _first(String? after, Future<VideoPage> Function() ask) =>
      after == null ? Retry.run('лента', ask) : ask();

  Future<VideoPage> playlists({String? after}) async =>
      VideoPage(PlaylistReader.playlists(await _browse('FElibrary', null)));

  Future<VideoPage> _personal(String id, String? after) async => FeedReader.page(await _browse(id, after));

  /// Личное открывает телевизионный клиент: вход по коду действует только для него.
  Future<Json> _browse(String id, String? after) async {
    final account = await _tube.token();
    if (account == null) throw const SignInRequired('Войдите в аккаунт');
    return _tube.send(
      'browse',
      ClientProfile.tv,
      after == null ? {'browseId': id} : {'continuation': after},
      account: account,
    );
  }

  /// Ленту Shorts YouTube закрыл для всех клиентов, остался поиск по метке.
  Future<VideoPage> shorts({String? after}) async {
    final body = after == null ? {'query': '#shorts', 'params': _short} : {'continuation': after};
    final page = FeedReader.page(await _tube.send('search', ClientProfile.search, body));
    const longest = Duration(minutes: 3);
    return VideoPage([
      for (final video in page.videos)
        if (video.isShort || (video.duration ?? const Duration(days: 1)) <= longest) video.asShort,
    ], next: page.next);
  }

  Future<VideoPage> search(String query, {String? after, SearchFilter filter = const SearchFilter()}) async {
    final body = after == null ? {'query': query, 'params': ?filter.code} : {'continuation': after};
    return _first(after, () async => FeedReader.page(await _tube.send('search', ClientProfile.search, body)));
  }

  Future<void> setWatchLater(String videoId, {required bool isOn}) async {
    final change = isOn
        ? {'action': 'ACTION_ADD_VIDEO', 'addedVideoId': videoId}
        : {'action': 'ACTION_REMOVE_VIDEO', 'removedVideoId': videoId};
    final answer = await _act('browse/edit_playlist', {
      'playlistId': 'WL',
      'actions': [change],
    });
    // Правка сделана, только если YouTube её подтвердил.
    final status = answer['status'].string;
    final isDone = status == null
        ? answer['playlistEditResults'].list.isNotEmpty
        : const {'STATUS_SUCCEEDED', 'STATUS_SUCCESS', 'SUCCEEDED', 'OK'}.contains(status);
    if (answer['error'].exists || !isDone) throw const Unavailable('YouTube не подтвердил изменение');
  }

  /// «Не интересует». Код отзыва лежит в меню страницы ролика.
  Future<void> dislikeTopic(String videoId) async {
    final page = await _act('next', {'videoId': videoId});
    for (final item in page.all('menuServiceItemRenderer')) {
      if (item.at(['icon', 'iconType']).string != 'NOT_INTERESTED') continue;
      final token = item.at(['serviceEndpoint', 'feedbackEndpoint', 'feedbackToken']).string;
      if (token == null) continue;
      await _act('feedback', {
        'feedbackTokens': [token],
      });
      return;
    }
  }

  Future<Json> _act(String endpoint, Map<String, Object?> body) async {
    final account = await _tube.token();
    if (account == null) throw const SignInRequired('Войдите в аккаунт');
    return _tube.send(endpoint, ClientProfile.tv, body, account: account);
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
