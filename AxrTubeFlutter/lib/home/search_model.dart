import 'dart:async';

import 'package:flutter/foundation.dart';

import '../channel/channel.dart';
import '../channel/channels.dart';
import '../core/saved_map.dart';
import '../feed/feeds.dart';
import '../feed/paged_feed.dart';
import '../feed/search_filter.dart';
import '../feed/video.dart';

/// Поиск: прошлые запросы, подсказки и выдача в порядке YouTube.
class SearchModel extends ChangeNotifier {
  SearchModel(this._feeds, this._channels, this._memory);

  static const _pause = Duration(milliseconds: 300), _remembered = 20;

  final Feeds _feeds;
  final Channels _channels;
  final SavedMap _memory;
  late final results = PagedFeed(_load, name: () => 'search')..addListener(notifyListeners);
  List<String> hints = const [];
  List<Channel> channels = const [];
  SearchFilter filter = const SearchFilter();

  /// По этому запросу показана выдача; `null` — человек ещё набирает.
  String? query;
  Timer? _typing;
  int _question = 0;
  bool _isClosed = false;

  List<String> get recent => switch (_memory['searches']) {
    final List<Object?> list => [...list.whereType<String>()],
    _ => const [],
  };

  void forget(String text) => _keep([...recent.where((other) => other != text)]);
  void forgetAll() => _keep(const []);

  void _keep(List<String> list) {
    _memory['searches'] = list.isEmpty ? null : list;
    notifyListeners();
  }

  void typed(String text) {
    _typing?.cancel();
    if (text.trim().isEmpty) {
      _question++;
      hints = const [];
      query = null;
      return notifyListeners();
    }
    _typing = Timer(_pause, () => unawaited(_ask(text)));
  }

  Future<void> _ask(String text) async {
    final question = ++_question;
    try {
      final found = await _feeds.suggestions(text);
      if (_isClosed || question != _question) return;
      hints = found;
      notifyListeners();
    } on Exception {
      // без подсказок искать всё равно можно
    }
  }

  Future<void> search(String text) async {
    _typing?.cancel();
    _question++;
    query = text;
    if (_memory['keepsHistory'] != false) {
      _keep([text, ...recent.where((other) => other != text).take(_remembered - 1)]);
    }
    await _start();
  }

  Future<void> apply(SearchFilter wanted) async {
    filter = wanted;
    query == null ? notifyListeners() : await _start();
  }

  Future<void> refresh() => Future.wait([results.refresh(), _findChannels()]);

  Future<void> _start() {
    channels = const [];
    results.clear();
    return refresh();
  }

  Future<VideoPage> _load({String? after}) => _feeds.search(query ?? '', after: after, filter: filter);

  /// Каналы ищутся отдельно и только без условий.
  Future<void> _findChannels() async {
    final text = query;
    if (text == null || !filter.isDefault) return;
    try {
      final found = await _channels.search(text);
      if (_isClosed || text != query || !filter.isDefault) return;
      channels = found;
      notifyListeners();
    } on Exception {
      // ролики покажем и без каналов
    }
  }

  @override
  void dispose() {
    _isClosed = true;
    _typing?.cancel();
    results.dispose();
    super.dispose();
  }
}
