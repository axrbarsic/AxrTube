import 'package:flutter/foundation.dart';

import '../sense/facts.dart';
import '../youtube/errors.dart';
import '../youtube/retry.dart';
import 'feed_shelf.dart';
import 'video.dart';

typedef LoadPage = Future<VideoPage> Function({String? after});

/// Лента, которая подгружается по мере прокрутки.
class PagedFeed extends ChangeNotifier {
  /// Со [shelf] лента сначала показывает то, что было в прошлый раз под этим именем. С [onlyOffline]
  /// прошлая лента появляется, лишь когда новая не пришла: ролик Shorts под пальцем меняться не должен.
  PagedFeed(this._load, {this._shelf, this._name, this._onlyOffline = false}) {
    _alive.add(this);
  }

  static final _alive = <PagedFeed>{};

  /// «Не интересует»: ролик исчезает из всех открытых лент сразу.
  static void hide(String videoId) {
    for (final feed in [..._alive]) {
      feed.remove(videoId);
    }
  }

  final FeedShelf? _shelf;
  final String Function()? _name;
  final bool _onlyOffline;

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

  /// На экране лента прошлого раза, свежая ещё не пришла.
  bool showsSaved = false;
  VideoPage? _waiting;
  bool _isBrowsing = false;

  /// Пока листают сохранённую ленту, свежая ждёт возврата наверх: ролики не должны меняться под пальцем.
  set isBrowsing(bool value) {
    _isBrowsing = value;
    final page = _waiting;
    if (value || page == null) return;
    _show(page);
    notifyListeners();
  }

  bool get hasMore => _next != null;

  void _showSaved() {
    final shelf = _shelf, name = _name;
    if (shelf == null || name == null || videos.isNotEmpty) return;
    videos = shelf.videos(name());
    showsSaved = videos.isNotEmpty;
  }

  void _save(List<Video> videos, int epoch) {
    if (_name case final name?) _shelf?.save(name(), videos, epoch: epoch);
  }

  void _show(VideoPage page) {
    final ids = <String>{};
    videos = [...page.videos.where((video) => ids.add(video.id))];
    _next = page.next;
    _waiting = null;
    showsSaved = false;
    replaced++;
  }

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
    _waiting = null;
    showsSaved = false;
    loadedAt = null;
    problem = null;
    isLoading = false;
    isLoadingMore = false;
    didFailMore = false;
    needsSignIn = false;
  }

  /// Прежние ролики остаются на экране, пока не придут новые.
  Future<void> refresh() async {
    final round = ++_round, epoch = _shelf?.epoch ?? 0;
    if (!_onlyOffline) _showSaved();
    isLoading = true;
    isLoadingMore = false;
    didFailMore = false;
    problem = null;
    notifyListeners();
    try {
      final page = await Facts.timed('лента ${_name?.call() ?? 'другая'}', _load);
      if (_isClosed || round != _round) return;
      _save(page.videos, epoch);
      if (showsSaved && _isBrowsing) {
        _waiting = page;
      } else {
        _show(page);
      }
      loadedAt = DateTime.now();
      needsSignIn = false;
    } on Exception catch (error) {
      if (_isClosed || round != _round) return;
      needsSignIn = error is SignInRequired;
      problem = error is TubeError ? '$error' : 'Не удалось загрузить ленту. Проверьте подключение.';
      if (needsSignIn) {
        videos = const [];
        _next = null;
        showsSaved = false;
      } else {
        _showSaved();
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
        final asked = _next, page = await Retry.run('лента', () => _load(after: asked));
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
    if (!videos.any((video) => video.id == videoId)) return;
    videos = [...videos.where((video) => video.id != videoId)];
    _save(videos, _shelf?.epoch ?? 0);
    notifyListeners();
  }

  @override
  void dispose() {
    _isClosed = true;
    _alive.remove(this);
    super.dispose();
  }
}
