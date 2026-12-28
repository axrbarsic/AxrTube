import 'package:flutter/material.dart';

import '../app/pages.dart';
import '../downloads/downloads_tab.dart';
import '../look/glass.dart';
import '../shorts/shorts_tab.dart';
import '../torrents/films_tab.dart';
import 'home_tab.dart';
import 'subscriptions_tab.dart';
import 'you_tab.dart';

/// Открытые вкладки, у каждой своя стопка страниц. Вкладку строим при первом заходе: лишние ленты не грузим.
class TabStack extends StatefulWidget {
  const TabStack({required this.pages, required this.tabs, required this.bottom, super.key});

  final Pages pages;
  final List<AppTab> tabs;

  /// Сколько места снизу закрыто панелями.
  final double bottom;

  static Widget root(AppTab tab) => switch (tab) {
    AppTab.home => const HomeTab(),
    AppTab.shorts => const ShortsTab(),
    AppTab.subscriptions => const SubscriptionsTab(),
    AppTab.films => const FilmsTab(),
    AppTab.downloads => const DownloadsTab(),
    AppTab.you => const YouTab(),
  };

  @override
  State<TabStack> createState() => _TabStackState();
}

class _TabStackState extends State<TabStack> {
  final _opened = <AppTab>{};

  @override
  Widget build(BuildContext context) {
    final tab = widget.pages.tab;
    _opened
      ..add(tab)
      ..retainAll(widget.tabs);
    return TabBarHeight(
      height: widget.bottom,
      child: Stack(
        children: [
          for (final item in _opened)
            Positioned.fill(
              key: ValueKey(item),
              child: Offstage(
                offstage: item != tab,
                child: TickerMode(
                  enabled: item == tab,
                  child: HeroControllerScope.none(
                    child: Navigator(
                      key: widget.pages.navigators[item],
                      onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => TabStack.root(item)),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
