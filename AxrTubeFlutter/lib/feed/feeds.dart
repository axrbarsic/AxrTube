import 'dart:convert';

import '../core/json.dart';
import '../youtube/client_profile.dart';
import '../youtube/errors.dart';
import '../youtube/innertube.dart';
import '../youtube/retry.dart';
import 'feed_reader.dart';
import 'playlist_reader.dart';
import 'search_filter.dart';
import 'shelves.dart';
import 'video.dart';

/// Темы Главной. «Все» — сама Главная, остальные — настоящие разделы YouTube.
enum HomeTopic {
  all('Все'),
  music('Музыка', page: 'FEmusic_home', own: 'FEtopics_music', words: 'music'),
  gaming('Видеоигры', page: 'FEgaming', own: 'FEtopics_gaming', words: 'gaming'),
  // На сайте своей страницы у новостей нет.
  news('Новости', own: 'FEtopics_news', words: 'news today'),
  live('Трансляции', page: 'FElive_home', own: 'FEtopics_live', words: 'live stream'),
  sports('Спорт', page: 'FEsportsau', own: 'FEtopics_sports', words: 'sports');

  const HomeTopic(this.title, {this.page, this.own, this.words = ''});
  final String title, words;

  /// Раздел на сайте для гостя и личный для того, кто вошёл.
  final String? page, own;
}

/// Главная, подписки, история, плейлисты, похожие и поиск.
class Feeds {
  const Feeds(this._tube);

  /// Продолжение понимает только тот, кто его выдал, поэтому найденное поиском помечено.
  static const _foundBySearch = 'search:';

  final InnerTube _tube;

  /// С одной тематической полки: дальше лента не разбавляется, а забивается одним и тем же.
  static const _perTheme = 3, _perTopic = 6;

  /// Без входа отвечает сайт, со входом телевизионный клиент.
  Future<VideoPage> home({String? after}) async {
    final account = await _tube.token();
    if (account != null) return _shelved('FEwhat_to_watch', after, account);
    return _guest(after == null ? {'browseId': 'FEwhat_to_watch'} : {'continuation': after});
  }

  Future<VideoPage> _guest(Map<String, Object?> body) async =>
      FeedReader.page(await _tube.send('browse', ClientProfile.web, body));

  /// Страница из полок: сначала вглубь листается главная, потом понемногу с остальных. [isTopic] — раздел: там
  /// главной полки нет, все на одну тему.
  Future<VideoPage> _shelved(String id, String? after, String account, {bool isTopic = false}) async {
    Future<Json> ask(Map<String, Object?> body) => _tube.send('browse', ClientProfile.tv, body, account: account);
    if (after == null) {
      final answer = await ask({'browseId': id}), shelves = Shelves.read(answer);
      if (shelves.all.isEmpty) return FeedReader.page(answer);
      if (isTopic) return shelves.mixed(_perTopic);
      final first = shelves.home, more = first.next;
      if (shelves.all.first.next == null || more == null) return first;
      try {
        // На полке сразу видно всего пять роликов: берём и продолжение, оно приходит за четверть секунды.
        final second = await _shelved(id, more, account), known = {for (final video in first.videos) video.id};
        return VideoPage([
          ...first.videos,
          ...second.videos.where((video) => !known.contains(video.id)),
        ], next: second.next);
      } on Exception {
        return first;
      }
    }
    final next = Shelves.split(after);
    if (next?.main case final main?) {
      final page = FeedReader.page(await ask({'continuation': main}));
      return VideoPage(page.videos, next: Shelves.join(page.next, next!.rest));
    }
    final answer = await ask({'continuation': next?.rest ?? after});
    return next == null ? FeedReader.page(answer) : Shelves.read(answer).mixed(isTopic ? _perTopic : _perTheme);
  }

  Future<VideoPage> topic(HomeTopic topic, {String? after}) async {
    if (topic == HomeTopic.all) return home(after: after);
    final account = await _tube.token();
    if (topic.own case final own? when account != null && (after == null || Shelves.split(after) != null)) {
      try {
        final found = await _shelved(own, after, account, isTopic: true);
        if (after != null || found.videos.isNotEmpty) return found;
      } on Exception {
        if (after != null) rethrow;
        // личный раздел не отдали: берём общий
      }
    }
    final page = topic.page;
    if (page == null) return search(topic.words, after: after);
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
