import 'dart:async';

import 'package:flutter/material.dart';

import '../app/pages.dart';
import '../app/services.dart';
import '../channel/channel_strip.dart';
import '../channel/followed.dart';
import '../feed/feed_view.dart';
import '../feed/news.dart';
import '../feed/paged_feed.dart';
import '../feed/video.dart';
import '../feed/visibility.dart';
import '../look/glass.dart';
import '../look/look.dart';
import '../shorts/shorts_shelf.dart';
import 'chrome.dart';
import 'seen.dart';
import 'tab_scroll.dart';

/// Подписки: ряд каналов, фильтры и свежие ролики. Гость видит каналы этого устройства.
class SubscriptionsTab extends StatefulWidget {
  const SubscriptionsTab({super.key});

  @override
  State<SubscriptionsTab> createState() => _SubscriptionsTabState();
}

class _SubscriptionsTabState extends State<SubscriptionsTab> with TabScroll {
  late final Services _services = Scope.of(context);
  late final PagedFeed _feed = PagedFeed(_load, shelf: _services.shelf, name: () => 'subscriptions');
  late bool _wasSignedIn = _services.account.isSignedIn;
  SubscriptionFilter _filter = SubscriptionFilter.all;
  bool _isSelected = false, _isReady = false;

  @override
  AppTab get tab => AppTab.subscriptions;

  Future<VideoPage> _load({String? after}) async {
    if (!_services.account.isSignedIn) return _services.followed.guestVideos();
    final page = await _services.feeds.subscriptions(after: after);
    // Новые страницы только дописываются: список под пальцем не должен перестраиваться.
    return after == null ? VideoPage(Followed.newestFirst(page.videos), next: page.next) : page;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isReady) return;
    _isReady = true;
    _services.account.addListener(_accountChanged);
    _services.pages.addListener(_tabChanged);
    _feed.addListener(_received);
    unawaited(_feed.refresh());
    unawaited(_services.followed.open());
    _tabChanged();
  }

  void _accountChanged() {
    if (_wasSignedIn == _services.account.isSignedIn) return;
    _wasSignedIn = _services.account.isSignedIn;
    if (!_wasSignedIn) _services.news.forget();
    _feed.clear();
    unawaited(_feed.refresh());
  }

  void _received() {
    if (_feed.isLoading || _feed.showsSaved) return;
    _services.news.receive(_feed.videos, isAccount: _services.account.isSignedIn);
  }

  void _tabChanged() {
    final isSelected = _services.pages.tab == tab;
    if (isSelected == _isSelected) return;
    _isSelected = isSelected;
    if (!isSelected) return _services.news.settle();
    // О новом могли узнать раньше, чем обновилась сама лента.
    final known = {for (final video in _feed.videos) video.id};
    final isBehind = known.isNotEmpty && _services.news.items.any((item) => !known.contains(item.id));
    WidgetsBinding.instance.addPostFrameCallback((_) => _services.news.visit());
    if (isAtTop && isBehind && !_feed.isLoading) unawaited(_feed.refresh());
  }

  @override
  Future<void> reload() async {
    final news = _services.news..dropShown();
    final before = {for (final video in _feed.videos) video.id};
    await Future.wait([_feed.refresh(), _services.followed.refresh()]);
    if (before.isEmpty || _feed.problem != null || !mounted) return;
    final found = [...news.items.where((item) => !before.contains(item.id))];
    _services.toasts.show(SubscriptionNews.summary(found), time: const Duration(seconds: 3));
  }

  @override
  void dispose() {
    _services.account.removeListener(_accountChanged);
    _services.pages.removeListener(_tabChanged);
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TabPage(
    builder: (context, insets) => ListenableBuilder(
      listenable: Listenable.merge([_feed, _services.settings, _services.news, _services.followed]),
      builder: (_, _) => _list(insets),
    ),
  );

  Widget _list(EdgeInsets insets) {
    final settings = _services.settings, now = DateTime.now();
    final filter = !settings.showShorts && _filter == SubscriptionFilter.shorts ? SubscriptionFilter.all : _filter;
    final items = [
      for (final video in _feed.videos)
        if ((settings.showShorts || !video.isShort) &&
            _services.visibility.shows(video) &&
            filter.matches(video, now: now))
          video,
    ];
    final ids = {for (final item in _services.news.items) item.id};
    final fresh = [if (filter == SubscriptionFilter.all) ...items.where((video) => ids.contains(video.id))];
    final isShorts = filter == SubscriptionFilter.shorts && items.isNotEmpty;
    return FeedList(
      feed: _feed,
      insets: insets,
      controller: scroll,
      onRefresh: reload,
      header: [
        if (isTabRefreshing) const SizedBox(height: 52, child: Spinner()),
        ChannelStrip(followed: _services.followed, news: _services.news),
        ChipRow(
          items: [
            ...SubscriptionFilter.values.where((item) => settings.showShorts || item != SubscriptionFilter.shorts),
          ],
          selected: filter,
          title: (item) => item.title,
          onSelect: (item) => setState(() => _filter = item),
        ),
        if (fresh.isNotEmpty) _NewHeader(count: fresh.length),
      ],
      videos: isShorts ? const [] : [...fresh, ...items.where((video) => !fresh.contains(video))],
      shelf: isShorts ? ShortsShelf(videos: items) : null,
      emptyText: _emptyText(filter),
      wrap: (video, card) {
        final seen = SeenAfterPause(
          key: ValueKey(video.id),
          isTracking: () => _isSelected,
          onSeen: () => _services.news.markShown(video.id),
          child: card,
        );
        return fresh.isNotEmpty && video == fresh.last ? Column(children: [seen, const _SeenDivider()]) : seen;
      },
    );
  }

  String _emptyText(SubscriptionFilter filter) {
    if (filter != SubscriptionFilter.all) return 'Для этого фильтра нет видео';
    if (!_services.account.isSignedIn && _services.followed.channels.isEmpty) {
      return 'Подпишитесь на каналы, чтобы видеть их новые видео';
    }
    return 'Нет новых видео';
  }
}

class _NewHeader extends StatelessWidget {
  const _NewHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    child: Row(
      spacing: 8,
      children: [
        CircleAvatar(radius: 4.5, backgroundColor: Look.of(context).accent),
        Text('Новое · $count', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      ],
    ),
  );
}

/// Черта между новым и тем, что уже видели.
class _SeenDivider extends StatelessWidget {
  const _SeenDivider();

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final line = Expanded(child: Container(height: 1, color: look.accent.withValues(alpha: 0.6)));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        spacing: 10,
        children: [
          line,
          Text(
            'Дальше вы уже видели',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: look.secondary),
          ),
          line,
        ],
      ),
    );
  }
}
