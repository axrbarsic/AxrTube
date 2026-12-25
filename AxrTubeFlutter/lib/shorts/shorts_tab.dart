import 'dart:async';

import 'package:flutter/material.dart';

import '../app/pages.dart';
import '../app/services.dart';
import '../feed/paged_feed.dart';
import '../home/search_screen.dart';
import '../look/glass.dart';
import '../look/press.dart';
import 'shorts_pager.dart';

/// Вкладка Shorts. Лента живёт, только пока вкладка открыта: иначе ролик играл бы за спиной.
class ShortsTab extends StatefulWidget {
  const ShortsTab({super.key});

  @override
  State<ShortsTab> createState() => _ShortsTabState();
}

class _ShortsTabState extends State<ShortsTab> {
  late final Services _services = Scope.of(context);
  late final _feed = PagedFeed(_services.feeds.shorts, shelf: _services.shelf, name: () => 'shorts', onlyOffline: true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_feed.loadedAt == null && !_feed.isLoading) unawaited(_feed.refresh());
  }

  @override
  void dispose() {
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black,
    child: ListenableBuilder(
      listenable: Listenable.merge([_feed, _services.pages]),
      builder: (context, _) => Stack(
        children: [
          Positioned.fill(bottom: TabBarHeight.of(context), child: _content()),
          Positioned(
            right: 6,
            top: MediaQuery.paddingOf(context).top,
            child: IconPress(
              Icons.search,
              label: 'Поиск',
              color: Colors.white,
              onTap: () => _services.pages.open(const SearchScreen()),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _content() {
    if (_services.pages.tab != AppTab.shorts) return const SizedBox.expand();
    if (_feed.videos.isNotEmpty) return ShortsPager(videos: _feed.videos, onNearEnd: _feed.more);
    if (_feed.problem != null || _feed.loadedAt != null) return ShortsTabMessage(onRetry: _feed.refresh);
    return const Center(child: CircularProgressIndicator(color: Colors.white));
  }
}
