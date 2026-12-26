import 'dart:async';

import 'package:flutter/foundation.dart';

import '../youtube/errors.dart';
import '../account/account.dart';
import '../core/saved_map.dart';
import '../feed/video.dart';
import '../feed/wording.dart';
import 'channel.dart';
import 'channels.dart';

/// Картинки каналов. Каждая спрашивается у YouTube один раз и запоминается на диске.
class Avatars extends ChangeNotifier {
  Avatars(this._channels, this._memory);

  static const _atOnce = 4, _limit = 1500;

  final Channels _channels;
  final SavedMap _memory;
  final _asked = <String>{};
  final _waiting = <String>[];
  int _running = 0;

  Uri? operator [](String? id) => switch (_memory[id ?? '']) {
    final String link => Uri.tryParse(link),
    _ => null,
  };

  /// Ставит вопрос в очередь; ответ придёт уведомлением.
  void ask(String? id) {
    if (id == null || id.isEmpty || _memory[id] != null || !_asked.add(id)) return;
    _waiting.add(id);
    unawaited(_run());
  }

  Future<void> _run() async {
    if (_running >= _atOnce || _waiting.isEmpty) return;
    _running++;
    // Последними просят то, что сейчас на экране.
    final id = _waiting.removeLast();
    try {
      final link = await _channels.picture(id);
      if (link != null) {
        final extra = _memory.keys.length - _limit;
        _memory.addAll({for (final old in _memory.keys.take(extra < 0 ? 0 : extra + 1)) old: null, id: '$link'});
        notifyListeners();
      }
    } on Exception {
      _asked.remove(id); // спросим в другой раз
    }
    _running--;
    unawaited(_run());
  }
}

/// Каналы, на которые подписан человек: из аккаунта, а у гостя с этого устройства.
/// Закреплённые каналы стоят первыми.
class Followed extends ChangeNotifier {
  Followed(this._channels, this._account, this._memory) {
    _account.addListener(_accountChanged);
    _wasSignedIn = _account.isSignedIn;
  }

  static const _atOnce = 4;

  final Channels _channels;
  final Account _account;
  final SavedMap _memory;
  late bool _wasSignedIn;
  List<Channel> _found = const [];
  int _round = 0;
  bool isLoading = false, isLoaded = false;
  String? problem;

  List<Channel> _saved(String key) => switch (_memory[key]) {
    final List<Object?> list => [...list.whereType<Map<String, Object?>>().map(Channel.fromMap)],
    _ => const [],
  };

  void _keep(String key, List<Channel> list) => _memory[key] = [for (final channel in list) channel.toMap()];

  List<Channel> get pinned => _saved('pinned');
  bool isPinned(String id) => pinned.any((channel) => channel.id == id);

  /// Закреплённые, затем остальные по алфавиту.
  List<Channel> get channels {
    final fresh = {for (final channel in _found) channel.id: channel}, top = pinned;
    final ids = {for (final channel in top) channel.id};
    return [
      for (final channel in top) fresh[channel.id] ?? channel,
      ..._found.where((channel) => !ids.contains(channel.id)),
    ];
  }

  /// `null` — неизвестно: список YouTube бывает неполным, и кого в нём нет, тот не обязательно отписан.
  bool? contains(String id) {
    if (_known[id] case final known?) return known;
    if (_found.any((channel) => channel.id == id)) return true;
    return _account.isSignedIn || !isLoaded ? null : false;
  }

  /// Что YouTube уже говорил о подписках аккаунта: верная кнопка видна сразу и без сети.
  late final _known = <String, bool>{
    if (_memory['known'] case final Map<String, Object?> saved)
      for (final MapEntry(:key, :value) in saved.entries)
        if (value is bool) key: value,
  };
  final _asked = <String>{};

  void _learn(Map<String, bool> news) {
    if (news.entries.every((one) => _known[one.key] == one.value)) return;
    _known.addAll(news);
    _memory['known'] = _known;
  }

  /// Узнаёт об одном канале, не загружая весь список. `video` — любой его ролик.
  Future<void> ask(String channel, String video) async {
    if (!_account.isSignedIn || !_asked.add(video)) return;
    try {
      final found = await _channels.subscription(video);
      // У совместного ролика кнопка может относиться к другому автору.
      if (found == null || found.channelId != channel || !_account.isSignedIn) return;
      _learn({channel: found.isOn});
      notifyListeners();
    } on Exception {
      _asked.remove(video); // нажатие на кнопку спросит ещё раз
    }
  }

  void togglePin(Channel channel) {
    final list = pinned;
    _keep('pinned', isPinned(channel.id) ? [...list.where((other) => other.id != channel.id)] : [...list, channel]);
    notifyListeners();
  }

  void _accountChanged() {
    if (_wasSignedIn == _account.isSignedIn) return;
    _wasSignedIn = _account.isSignedIn;
    _found = const [];
    _known.clear();
    _memory['known'] = null;
    _asked.clear();
    isLoaded = false;
    unawaited(refresh());
  }

  Future<void> open() async {
    // Экран зовёт отсюда, пока сам строится: сообщить ему новости можно только после этого.
    await null;
    if (!_account.isSignedIn || !isLoaded && !isLoading) await refresh();
  }

  Future<void> refresh() async {
    final round = ++_round;
    if (!_account.isSignedIn) {
      _found = [..._saved('followed')]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      isLoading = false;
      isLoaded = true;
      problem = null;
      return notifyListeners();
    }
    isLoading = true;
    problem = null;
    notifyListeners();
    try {
      final found = await _channels.followed();
      if (round != _round) return;
      _found = found;
      _learn({for (final channel in found) channel.id: true});
      isLoaded = true;
    } on Exception catch (error) {
      if (round != _round) return;
      problem = reasonOf(error);
    }
    isLoading = false;
    notifyListeners();
  }

  /// Аккаунт подписывается на YouTube, гость — на этом устройстве.
  Future<void> setFollowed(Channel channel, {required bool isOn}) async {
    if (_account.isSignedIn) {
      await _channels.subscribe(channel.id, isOn: isOn);
    } else {
      _keep('followed', [..._saved('followed').where((other) => other.id != channel.id), if (isOn) channel]);
    }
    if (_account.isSignedIn) _learn({channel.id: isOn});
    _found = [..._found.where((other) => other.id != channel.id), if (isOn) channel]
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    notifyListeners();
  }

  /// Новые ролики каналов гостя: каждый канал спрашивается отдельно.
  Future<VideoPage> guestVideos() async {
    final waiting = _saved('followed'), found = <Video>[];
    var failures = 0;
    Future<void> work() async {
      while (waiting.isNotEmpty) {
        final channel = waiting.removeLast();
        try {
          final (_, page) = await _channels.open(channel.id);
          found.addAll(page.videos.take(15).map((video) => video.of(channel.id, channel.title)));
        } on Exception {
          failures++;
        }
      }
    }

    final total = waiting.length;
    await Future.wait([for (var place = 0; place < _atOnce; place++) work()]);
    if (total > 0 && failures == total) throw const Offline();
    return VideoPage(newestFirst(found));
  }

  /// Порядок по давности; у кого она неизвестна, тот ниже.
  static List<Video> newestFirst(List<Video> videos) {
    final rows = [for (final (place, video) in videos.indexed) (place, Wording.age(video.published ?? ''), video)]
      ..sort(
        (a, b) => switch ((a.$2, b.$2)) {
          (final a?, final b?) when a != b => a.compareTo(b),
          (_?, null) => -1,
          (null, _?) => 1,
          _ => a.$1.compareTo(b.$1),
        },
      );
    return [for (final row in rows) row.$3];
  }

  @override
  void dispose() {
    _account.removeListener(_accountChanged);
    super.dispose();
  }
}

class Offline implements Exception {
  const Offline();

  @override
  String toString() => 'Не удалось загрузить ленту. Проверьте подключение.';
}
