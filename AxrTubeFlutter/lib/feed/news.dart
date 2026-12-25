import 'package:flutter/foundation.dart';

import '../core/saved_map.dart';
import 'video.dart';
import 'wording.dart';

/// Новый ролик подписок: чей он и когда замечен.
typedef NewsItem = ({String id, String? channelId, String channel, DateTime foundAt});

/// Что в подписках появилось с прошлого захода. Новым считается ролик, которого в ленте
/// ещё не было, а не просто самый верхний: YouTube иногда вставляет ролики в середину.
class SubscriptionNews extends ChangeNotifier {
  SubscriptionNews(this._saved) {
    _known = {..._strings('known')};
    _visitedAt = DateTime.tryParse('${_saved['visitedAt']}');
    if (_saved['items'] case final List<Object?> items) {
      _items = [...items.whereType<Map<String, Object?>>().map(_read).nonNulls];
    }
    hasUnvisited = _items.any((item) => _visitedAt == null || item.foundAt.isAfter(_visitedAt!));
  }

  static const _knownLimit = 3000, _lifetime = Duration(days: 7);

  /// Вставленный в середину ролик новый, только если вышел недавно: у нового канала там вся его история.
  static const _lateArrival = Duration(days: 3);

  final SavedMap _saved;
  late Set<String> _known;
  DateTime? _visitedAt;
  List<NewsItem> _items = const [];

  /// Уже побывали на экране, но раздел «Новое» пока держится.
  final _shown = <String>{}, _opened = <String>{};
  bool hasUnvisited = false;

  /// Раздел «Новое» на экране: не меняется, пока человек с вкладки не ушёл.
  List<NewsItem> get items => _items;

  Iterable<String> _strings(String key) => switch (_saved[key]) {
    final List<Object?> list => list.whereType<String>(),
    _ => const [],
  };

  static NewsItem? _read(Map<String, Object?> map) {
    final at = DateTime.tryParse('${map['at']}');
    if (at == null) return null;
    return (id: '${map['id']}', channelId: map['channelId'] as String?, channel: '${map['channel']}', foundAt: at);
  }

  bool isNew(String id) => !_opened.contains(id) && _items.any((item) => item.id == id);

  /// По имени сверяемся, только если номера YouTube не прислал.
  bool hasNews(String channelId, String title) => _items.any(
    (item) =>
        !_opened.contains(item.id) && (item.channelId == null ? item.channel == title : item.channelId == channelId),
  );

  /// Лента как она пришла, сверху вниз. Повторный показ той же ленты ничего не меняет.
  void receive(List<Video> videos, {required bool isAccount, DateTime? at}) {
    if (videos.isEmpty) return;
    final now = at ?? DateTime.now(), visited = _visitedAt;
    if (visited == null || _saved['isAccount'] != isAccount) {
      // Первое знакомство с лентой: сравнивать не с чем, поэтому нового в ней нет.
      _reset();
      _known = {for (final video in videos) video.id};
      _visitedAt = now;
      _saved['isAccount'] = isAccount;
      return _save();
    }
    final lastKnown = videos.lastIndexWhere((video) => _known.contains(video.id)), before = _known.length;
    final found = [
      for (final (place, video) in videos.indexed)
        if (_known.add(video.id) && !video.isShort && _isFresh(video, place < lastKnown, visited, now))
          (id: video.id, channelId: video.channelId, channel: video.channel, foundAt: now),
    ];
    final alive = _items.where((item) => now.difference(item.foundAt) < _lifetime).toList();
    if (_known.length == before && alive.length == _items.length) return;
    if (_known.length > _knownLimit) _known = _known.skip(_known.length - _knownLimit).toSet();
    _items = [...found, ...alive];
    if (found.isNotEmpty) hasUnvisited = true;
    _save();
  }

  static bool _isFresh(Video video, bool wasSkipped, DateTime visited, DateTime now) {
    final age = Wording.age(video.published ?? '');
    if (age == null) return wasSkipped;
    final date = now.subtract(age);
    return date.isAfter(visited) || wasSkipped && date.isAfter(visited.subtract(_lateArrival));
  }

  /// Карточка побыла на экране.
  void markShown(String id) {
    if (_items.any((item) => item.id == id) && _shown.add(id)) _save();
  }

  /// Ролик открыли, где бы он ни встретился.
  void markOpened(String id) {
    if (!isNew(id)) return;
    _opened.add(id);
    _shown.add(id);
    _save();
  }

  /// Лента открыта: точка на вкладке своё дело сделала.
  void visit() {
    if (!hasUnvisited) return;
    hasUnvisited = false;
    notifyListeners();
  }

  /// Ленту обновляют: просмотренное больше не новое.
  void dropShown() {
    if (_shown.isEmpty) return;
    _items = [..._items.where((item) => !_shown.contains(item.id))];
    _shown.clear();
    _opened.clear();
    _save();
  }

  /// Человек ушёл с вкладки.
  void settle({DateTime? at}) {
    if (_visitedAt == null) return;
    dropShown();
    hasUnvisited = false;
    _visitedAt = at ?? DateTime.now();
    _save();
  }

  /// Подписки принадлежат аккаунту: после выхода помнить их нельзя.
  void forget() {
    _reset();
    _save();
  }

  void _reset() {
    _known = {};
    _items = const [];
    _shown.clear();
    _opened.clear();
    _visitedAt = null;
    hasUnvisited = false;
  }

  void _save() {
    _saved.addAll({
      'known': _known.toList(),
      'visitedAt': _visitedAt?.toIso8601String(),
      'items': [
        for (final item in _items)
          if (!_shown.contains(item.id))
            {'id': item.id, 'channelId': item.channelId, 'channel': item.channel, 'at': item.foundAt.toIso8601String()},
      ],
    });
    notifyListeners();
  }

  /// Что сказать после обновления ленты.
  static String summary(List<NewsItem> found) {
    if (found.isEmpty) return 'Нового нет';
    final names = {for (final item in found) item.channel}.where((name) => name.isNotEmpty).toList();
    final head = 'Появилось новых: ${found.length}';
    if (names.isEmpty) return head;
    return '$head\n${names.take(3).join(', ')}${names.length > 3 ? ' и ещё ${names.length - 3}' : ''}';
  }
}
