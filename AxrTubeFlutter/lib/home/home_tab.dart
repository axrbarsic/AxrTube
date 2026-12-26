import 'dart:async';

import 'package:flutter/material.dart';

import '../app/pages.dart';
import '../app/services.dart';
import '../feed/feed_view.dart';
import '../feed/feeds.dart';
import '../feed/paged_feed.dart';
import '../look/glass.dart';
import '../shorts/shorts_shelf.dart';
import 'chrome.dart';
import 'tab_scroll.dart';

/// Главная: темы, ролики в порядке YouTube и полка Shorts после второго.
class HomeTab extends StatefulWidget {
  const HomeTab({super.key});

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> with TabScroll, WidgetsBindingObserver {
  /// Лента старше получаса обновляется сама, если человек стоит в самом её начале.
  static const _stale = Duration(minutes: 30);

  HomeTopic _topic = HomeTopic.all;
  late final PagedFeed _feed = PagedFeed(
    ({after}) => _services.feeds.topic(_topic, after: after),
    shelf: _services.shelf,
    name: () => 'home-${_topic.name}',
  );
  late final Services _services = Scope.of(context);
  late bool _wasSignedIn = _services.account.isSignedIn;
  int _replaced = 0;

  @override
  AppTab get tab => AppTab.home;

  @override
  Future<void> reload() => _feed.refresh();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scroll.addListener(() => _feed.isBrowsing = !isAtTop);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_feed.loadedAt != null || _feed.isLoading) return;
    _services.account.addListener(_accountChanged);
    _services.pages.addListener(_tabChanged);
    _feed.addListener(_feedChanged);
    unawaited(_feed.refresh());
  }

  void _accountChanged() {
    if (_wasSignedIn == _services.account.isSignedIn) return;
    _wasSignedIn = _services.account.isSignedIn;
    _feed.clear();
    unawaited(_feed.refresh());
  }

  /// Лента заменена целиком: возвращаемся к её началу.
  void _feedChanged() {
    if (_replaced == _feed.replaced) return;
    _replaced = _feed.replaced;
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isSelected) _refreshStale();
  }

  bool _isSelected = true;

  void _tabChanged() {
    final isSelected = _services.pages.tab == tab;
    if (isSelected == _isSelected) return;
    _isSelected = isSelected;
    if (isSelected) _refreshStale();
  }

  /// В боевом режиме лента обновляется только по жесту человека.
  void _refreshStale() {
    final loaded = _feed.loadedAt;
    if (_services.settings.combatMode || !isAtTop || _feed.isLoading || _feed.isLoadingMore) return;
    if (loaded == null ? _feed.showsSaved : DateTime.now().difference(loaded) > _stale) unawaited(_feed.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _services.account.removeListener(_accountChanged);
    _services.pages.removeListener(_tabChanged);
    _feed.dispose();
    super.dispose();
  }

  void _select(HomeTopic topic) {
    if (topic == _topic) return;
    setState(() => _topic = topic);
    _feed.clear();
    unawaited(_feed.refresh());
  }

  @override
  Widget build(BuildContext context) => TabPage(
    extraHeight: 48,
    extra: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ChipRow(items: HomeTopic.values, selected: _topic, title: (topic) => topic.title, onSelect: _select),
    ),
    builder: (context, insets) => ListenableBuilder(
      listenable: Listenable.merge([_feed, _services.settings]),
      builder: (_, _) {
        final shown = _feed.videos.where(_services.visibility.showsPicked);
        final shorts = _services.settings.showShorts ? [...shown.where((video) => video.isShort)] : const <Never>[];
        return FeedList(
          feed: _feed,
          insets: insets,
          controller: scroll,
          header: [if (isTabRefreshing) const SizedBox(height: 52, child: Spinner())],
          videos: [...shown.where((video) => !video.isShort)],
          shelf: shorts.isEmpty ? null : ShortsShelf(videos: shorts),
        );
      },
    ),
  );
}
