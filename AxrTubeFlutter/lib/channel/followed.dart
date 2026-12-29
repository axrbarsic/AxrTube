import 'dart:async';

import 'package:flutter/foundation.dart';

import '../youtube/errors.dart';
import '../account/account.dart';
import '../core/decisions.dart';
import '../core/saved_map.dart';
import '../feed/video.dart';
import '../feed/wording.dart';
import '../journal/journal.dart';
import 'channel.dart';
import 'channels.dart';
import 'follow_memory.dart';

/// Каналы, на которые подписан человек: из аккаунта, а у гостя с этого устройства.
/// Закреплённые каналы стоят первыми.
class Followed extends ChangeNotifier {
  Followed(this._channels, this._account, this._memory) {
    _account.addListener(_accountChanged);
    _wasSignedIn = _account.isSignedIn;
  }

  static const _log = AppLog('Channels'), _atOnce = 4;

  /// Не вышло узнать о подписке: чаще этого не переспрашиваем.
  static const _pause = Duration(seconds: 20);

  final Channels _channels;
  final Account _account;
  final SavedMap _memory;
  late final _notes = FollowMemory(_memory);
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
  bool isPinned(String id) => pinned.any((channel) => _notes.isSame(channel.id, id));

  /// Стало известно, что имя «@…» из ленты и номер «UC…» принадлежат одному каналу.
  void meet(String? name, String? id) {
    if (_notes.meet(name, id)) notifyListeners();
  }

  /// Закреплённые, затем остальные по алфавиту.
  List<Channel> get channels {
    final fresh = {for (final channel in _found) channel.id: channel}, top = pinned;
    final ids = {for (final channel in top) _notes.idOf(channel.id)};
    return [
      for (final channel in top) fresh[channel.id] ?? channel,
      // Одного автора лента может назвать и именем, и номером: в списке он нужен один раз.
      for (final channel in _found)
        if (ids.add(_notes.idOf(channel.id))) channel,
    ];
  }

  /// `null` — неизвестно: список YouTube бывает неполным, и кого в нём нет, тот не обязательно отписан.
  bool? contains(String id) {
    if (!_account.isSignedIn) return _saved('followed').any((channel) => _notes.isSame(channel.id, id));
    return _notes[id] ?? (_found.any((channel) => _notes.isSame(channel.id, id)) ? true : null);
  }

  final _asked = <String>{};
  final _failed = <String, DateTime>{};

  /// Узнаёт об одном канале, не загружая весь список. `video` — любой его ролик.
  Future<void> ask(String video) async {
    final now = DateTime.now(), failed = _failed[video];
    if (!_account.isSignedIn || failed != null && now.difference(failed) < _pause || !_asked.add(video)) return;
    try {
      final found = await _channels.subscription(video);
      // У совместного ролика кнопка может относиться к другому автору, поэтому верим номеру из ответа.
      if (found == null || !_account.isSignedIn) return;
      // Ответ устарел, пока шёл: спросим снова, когда ролик откроют ещё раз.
      if (!_decisions.trusts(found.channelId, now)) {
        _asked.remove(video);
        return;
      }
      _notes.decide(found.channelId, isOn: found.isOn);
      if (!found.isOn) _put(Channel(id: found.channelId, title: ''), isOn: false);
      notifyListeners();
    } on Exception catch (error) {
      _asked.remove(video);
      _failed[video] = now;
      _log.notice('подписка неизвестна: $error');
    }
  }

  late final _decisions = Decisions<bool>((id, isOn) async {
    try {
      await _channels.subscribe(id, isOn: isOn);
    } on Exception catch (error) {
      _log.notice('${isOn ? 'подписка' : 'отписка'} не дошла: $error');
      rethrow;
    }
  });

  /// Добавляет канал в список или убирает.
  void _put(Channel channel, {required bool isOn}) {
    bool isIt(Channel other) =>
        _notes.isSame(other.id, channel.id) ||
        other.id.startsWith('@') && channel.title.isNotEmpty && other.title == channel.title;
    _found = [..._found.where((other) => !isIt(other)), if (isOn) channel]..sort(_byTitle);
  }

  static int _byTitle(Channel a, Channel b) => a.title.toLowerCase().compareTo(b.title.toLowerCase());

  void togglePin(Channel channel) {
    final list = pinned;
    _keep(
      'pinned',
      isPinned(channel.id) ? [...list.where((other) => !_notes.isSame(other.id, channel.id))] : [...list, channel],
    );
    notifyListeners();
  }

  void _accountChanged() {
    if (_wasSignedIn == _account.isSignedIn) return;
    _wasSignedIn = _account.isSignedIn;
    _found = const [];
    // При запуске вход тоже «появляется»: узнанное о подписках забываем, только когда из аккаунта вышли.
    if (!_wasSignedIn) {
      _notes.forget();
      _decisions.forget();
    }
    _asked.clear();
    _failed.clear();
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
      _found = [..._saved('followed')]..sort(_byTitle);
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
      // Лента ещё помнит только что отписанного и не знает только что подписанного: здесь прав человек.
      _found = [
        ...found.where((channel) => _notes.decided(channel.id) != false),
        for (final channel in _found)
          if (_notes.decided(channel.id) == true && !found.any((other) => _notes.isSame(other.id, channel.id))) channel,
      ]..sort(_byTitle);
      _notes.learn(_found.map((channel) => channel.id));
      isLoaded = true;
    } on Exception catch (error) {
      if (round != _round) return;
      problem = reasonOf(error);
    }
    isLoading = false;
    notifyListeners();
  }

  /// Нажатие на кнопку. Она меняется сразу: аккаунт подписывается на YouTube, гость — на этом устройстве.
  /// Пока подписка неизвестна, нажатие только подписывает: отписать молча нельзя, а повторная подписка безвредна.
  /// Ответ — что вышло: `true` подписан, `false` отписан, `null` — об итоге скажет прежнее нажатие.
  Future<bool?> toggle(Channel channel) async {
    final before = contains(channel.id), wanted = before != true;
    if (!_account.isSignedIn) {
      _keep('followed', [
        ..._saved('followed').where((other) => !_notes.isSame(other.id, channel.id)),
        if (wanted) channel,
      ]);
      _put(channel, isOn: wanted);
      notifyListeners();
      return wanted;
    }
    final id = _notes.idOf(channel.id);
    void show({required bool? isOn}) {
      _notes.decide(id, isOn: isOn);
      _put(channel, isOn: isOn ?? false);
      notifyListeners();
    }

    show(isOn: wanted);
    final isDone = await _decisions.make(
      id,
      wanted,
      before: before,
      onRefused: (left) {
        // Обрыв бывает и после того, как YouTube всё принял: при случае сверимся.
        _asked.clear();
        show(isOn: left);
      },
    );
    if (isDone == false) throw const Refused();
    return isDone == null ? null : contains(id);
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

/// YouTube не принял решение: кнопка уже вернулась к прежнему.
class Refused implements Exception {
  const Refused();
}
