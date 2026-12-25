import 'package:flutter/foundation.dart';

import '../youtube/errors.dart';
import 'video.dart';

typedef LoadPage = Future<VideoPage> Function({String? after});

/// Лента, которая подгружается по мере прокрутки.
class PagedFeed extends ChangeNotifier {
  PagedFeed(this._load);

  /// Сколько страниц подряд листать, если показать на них нечего.
  static const _pagesInRow = 5;

  LoadPage _load;
  String? _next;
  int _round = 0;
  bool _isClosed = false;

  List<Video> videos = const [];
  bool isLoading = false, isLoadingMore = false;
  bool needsSignIn = false, didFailMore = false;
  String? problem;
  DateTime? loadedAt;

  /// Растёт, когда лента заменена целиком: экран возвращается к началу.
  int replaced = 0;

  bool get hasMore => _next != null;

  /// Другая лента на том же экране: прежние ролики исчезают сразу.
  Future<void> open(LoadPage load) {
    _load = load;
    clear();
    return refresh();
  }

  void clear() {
    _round++;
    videos = const [];
    _next = null;
    loadedAt = null;
    problem = null;
    isLoading = false;
    isLoadingMore = false;
    didFailMore = false;
    needsSignIn = false;
  }

  /// Прежние ролики остаются на экране, пока не придут новые.
  Future<void> refresh() async {
    final round = ++_round;
    isLoading = true;
    isLoadingMore = false;
    didFailMore = false;
    problem = null;
    notifyListeners();
    try {
      final page = await _load();
      if (_isClosed || round != _round) return;
      final ids = <String>{};
      videos = [...page.videos.where((video) => ids.add(video.id))];
      _next = page.next;
      loadedAt = DateTime.now();
      needsSignIn = false;
      replaced++;
    } on Exception catch (error) {
      if (_isClosed || round != _round) return;
      needsSignIn = error is SignInRequired;
      problem = error is TubeError ? '$error' : 'Не удалось загрузить ленту. Проверьте подключение.';
      if (needsSignIn) {
        videos = const [];
        _next = null;
      }
    }
    isLoading = false;
    notifyListeners();
  }

  Future<void> more() async {
    if (_next == null || isLoading || isLoadingMore) return;
    final round = _round;
    isLoadingMore = true;
    didFailMore = false;
    notifyListeners();
    try {
      final ids = {for (final video in videos) video.id};
      for (var step = 0; step < _pagesInRow && _next != null; step++) {
        final asked = _next, page = await _load(after: asked);
        if (_isClosed || round != _round) return;
        final fresh = [...page.videos.where((video) => ids.add(video.id))];
        videos = [...videos, ...fresh];
        _next = page.next == asked ? null : page.next;
        // Страница из одних Shorts может быть скрыта целиком, и лента перестала бы листаться.
        if (fresh.any((video) => !video.isShort) || fresh.isNotEmpty && videos.every((video) => video.isShort)) break;
      }
    } on Exception {
      if (_isClosed || round != _round) return;
      didFailMore = true;
    }
    isLoadingMore = false;
    notifyListeners();
  }

  void remove(String videoId) {
    videos = [...videos.where((video) => video.id != videoId)];
    notifyListeners();
  }

  @override
  void dispose() {
    _isClosed = true;
    super.dispose();
  }
}
