import 'dart:async';

import 'package:flutter/foundation.dart';

import '../account/account.dart';
import '../core/decisions.dart';
import '../core/saved_map.dart';
import '../feed/feeds.dart';
import '../feed/video.dart';
import '../look/toast.dart';
import 'sound_library.dart';

/// «Сохранить»: ролик попадает в «Смотреть позже» и на телефон.
class Saves extends ChangeNotifier {
  Saves(this._feeds, this._library, this._account, this._memory, this._toasts);

  /// Столько последних роликов «Смотреть позже» с других устройств скачиваются сами.
  static const autoLimit = 8;
  static const _removedLimit = 1000;

  final Feeds _feeds;
  final SoundLibrary _library;
  final Account _account;
  final SavedMap _memory;
  final Toasts _toasts;

  /// Качать ли картинку: решают экономия трафика и боевой режим.
  Future<bool> Function() wantsPicture = () async => false;

  List<Video> watchLater = const [];
  String? _next;
  bool isSyncing = false, didFail = false;
  DateTime? _syncedAt;

  bool get hasMore => _next != null;

  bool get downloadsWatchLater => _memory['watchLaterOff'] != true;
  set downloadsWatchLater(bool value) {
    _memory['watchLaterOff'] = value ? null : true;
    notifyListeners();
  }

  /// Удалённое руками само больше не скачивается.
  List<Object?> get _removed => switch (_memory['removed']) {
    final List<Object?> ids => ids,
    _ => const [],
  };

  void _setRemoved(String id, {required bool isRemoved}) {
    final ids = [..._removed.where((other) => other != id), if (isRemoved) id];
    _memory['removed'] = ids.sublist((ids.length - _removedLimit).clamp(0, ids.length));
  }

  /// Скачанная сама новинка сохранённой не считается.
  bool isSaved(String id) => _library.isWanted(id) || watchLater.any((video) => video.id == id);

  /// Только звук и без изменений в аккаунте.
  void download(Video video) => _download(video, withPicture: false);

  /// Кнопка «Скачать»: с картинкой, если экономия трафика её не запрещает.
  Future<void> downloadUsual(Video video) async => _download(video, withPicture: await wantsPicture());

  void _download(Video video, {required bool withPicture}) {
    if (video.isLive) return _toasts.show('Прямой эфир скачать нельзя');
    _setRemoved(video.id, isRemoved: false);
    final isReady = _library.progress(video.id) == 1;
    _library.download(video, withPicture: withPicture);
    final hasFilm = _library[video.id]?.film != null;
    _toasts.show(switch ((isReady, isReady ? hasFilm : withPicture)) {
      (true, true) => 'Видео сохранено и доступно без интернета',
      (true, false) => 'Звук сохранён и доступен без интернета',
      (false, true) => 'Сохранение видео в очереди',
      (false, false) => 'Сохранение звука в очереди',
    });
  }

  Future<void> save(Video video, {bool isSoundOnly = false}) async {
    if (video.isLive) return _toasts.show('Прямой эфир скачать нельзя');
    _download(video, withPicture: !isSoundOnly && await wantsPicture());
    if (!_account.isSignedIn || watchLater.any((other) => other.id == video.id)) return;
    await _change(video, video.id, isOn: true);
  }

  void removeLocal(String id) {
    _setRemoved(id, isRemoved: true);
    _library
      ..cancel(id)
      ..remove(id);
  }

  Future<void> remove(String id) async {
    removeLocal(id);
    if (!_account.isSignedIn) return;
    await _change(null, id, isOn: false);
  }

  /// Список меняется сразу, а при отказе YouTube ролик возвращается туда, где был.
  Future<void> _change(Video? video, String id, {required bool isOn}) async {
    final place = watchLater.indexWhere((other) => other.id == id), kept = place < 0 ? video : watchLater[place];
    void show({required bool isOn, int at = 0}) {
      watchLater = [...watchLater.where((other) => other.id != id)];
      if (isOn && kept != null) watchLater.insert(at.clamp(0, watchLater.length), kept);
      notifyListeners();
    }

    show(isOn: isOn);
    final isDone = await _decisions.make(
      id,
      isOn,
      before: place >= 0,
      onRefused: (left) => show(isOn: left ?? false, at: place),
    );
    if (isDone == false) _toasts.show('Не удалось изменить «Смотреть позже» в YouTube');
  }

  late final _decisions = Decisions<bool>((id, isOn) => _feeds.setWatchLater(id, isOn: isOn));

  Future<void> sync({bool isForced = false}) async {
    if (!_account.isSignedIn) {
      watchLater = const [];
      _next = null;
      _syncedAt = null;
      didFail = false;
      return notifyListeners();
    }
    final last = _syncedAt;
    if (isSyncing || !isForced && last != null && DateTime.now().difference(last) < const Duration(minutes: 5)) return;
    await _read(null);
    if (didFail || !downloadsWatchLater || _memory['combatMode'] == true) return;
    final withPicture = await wantsPicture();
    for (final video in watchLater.take(autoLimit)) {
      if (_library.progress(video.id) == null && !_removed.contains(video.id)) {
        _library.download(video, withPicture: withPicture);
      }
    }
  }

  Future<void> more() => isSyncing || _next == null ? Future.value() : _read(_next);

  Future<void> _read(String? after) async {
    isSyncing = true;
    didFail = false;
    notifyListeners();
    try {
      final asked = DateTime.now(), page = await _feeds.playlist('WL', after: after), ids = <String>{};
      // Ответ, спрошенный до нажатия, свежего решения не отменяет.
      bool isMine(Video video) => !_decisions.trusts(video.id, asked);
      watchLater = [
        ...[
          ...after != null ? watchLater : watchLater.where(isMine),
          ...page.videos.where((video) => !isMine(video)),
        ].where((video) => ids.add(video.id)),
      ];
      _next = page.next;
      _syncedAt = DateTime.now();
    } on Exception {
      didFail = true;
    }
    isSyncing = false;
    notifyListeners();
  }
}
