import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/saved_map.dart';
import '../feed/video.dart';
import 'rss_reader.dart';

export 'rss_reader.dart' show RssProblem;

/// Канал, добавленный по ссылке.
typedef RssFeed = ({String channelId, String title, bool isActive});

/// Ролики каналов, добавленных ссылкой: без аккаунта и в одном списке, новые сверху.
class RssFeeds extends ChangeNotifier {
  RssFeeds(this._http, this._memory);

  final http.Client _http;
  final SavedMap _memory;
  List<Video> videos = const [];
  bool isLoading = false, didFail = false;
  int _round = 0;

  /// Недавно добавленные сверху.
  List<RssFeed> get feeds => switch (_memory['feeds']) {
    final List<Object?> list => [
      for (final map in list.whereType<Map<String, Object?>>())
        (channelId: '${map['id']}', title: '${map['title']}', isActive: map['active'] != false),
    ],
    _ => const [],
  };

  void _keep(List<RssFeed> list) {
    _memory['feeds'] = [
      for (final feed in list) {'id': feed.channelId, 'title': feed.title, 'active': feed.isActive},
    ];
    notifyListeners();
  }

  Future<void> load() async {
    final round = ++_round;
    isLoading = true;
    didFail = false;
    notifyListeners();
    var failures = 0;
    final active = feeds.where((feed) => feed.isActive);
    final answers = await Future.wait([
      for (final feed in active)
        _read(feed.channelId).then<List<RssVideo>>(
          (answer) => answer.$2,
          onError: (Object _) {
            failures++;
            return const <RssVideo>[];
          },
        ),
    ]);
    if (round != _round) return;
    final found = [...answers.expand((list) => list)]..sort((a, b) => b.date.compareTo(a.date));
    // Без сети прежний список полезнее пустого.
    if (found.isNotEmpty || active.isEmpty) videos = [for (final item in found) item.video];
    didFail = failures > 0;
    isLoading = false;
    notifyListeners();
  }

  Future<(String, List<RssVideo>)> _read(String channelId) async {
    final link = Uri.https('www.youtube.com', '/feeds/videos.xml', {'channel_id': channelId});
    final answer = await _http.get(link).timeout(const Duration(seconds: 20));
    if (answer.statusCode != 200) throw const RssProblem('Лента не открылась');
    return RssReader.read(utf8.decode(answer.bodyBytes), channelId, DateTime.now());
  }

  /// Название берётся из самой ленты; заодно видно, что ссылка рабочая.
  Future<void> add(String link) async {
    final id = RssReader.channelOf(link);
    if (id == null) {
      throw const RssProblem('Нужна ссылка вида youtube.com/channel/UC… или ссылка на RSS-ленту канала.');
    }
    if (feeds.any((feed) => feed.channelId == id)) throw const RssProblem('Этот канал уже добавлен.');
    final String title;
    try {
      title = (await _read(id)).$1;
    } on Exception {
      throw const RssProblem('Лента не открылась. Проверьте ссылку и интернет.');
    }
    _keep([(channelId: id, title: title, isActive: true), ...feeds]);
    await load();
  }

  Future<void> remove(String id) {
    _keep([...feeds.where((feed) => feed.channelId != id)]);
    return load();
  }

  Future<void> setActive(String id, {required bool isOn}) {
    _keep([for (final feed in feeds) feed.channelId == id ? (channelId: id, title: feed.title, isActive: isOn) : feed]);
    return load();
  }
}
