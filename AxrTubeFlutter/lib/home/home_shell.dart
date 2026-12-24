import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../downloads/downloads_screen.dart';
import '../feed/feed_view.dart';
import '../feed/paged_feed.dart';
import '../feed/video.dart';
import '../player/mini_player.dart';
import '../settings/you_screen.dart';
import '../youtube/video_link.dart';
import 'search_screen.dart';

/// Вкладки, над ними свёрнутый плеер.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _tab = ValueNotifier(0);
  StreamSubscription<String>? _links;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _links ??= Scope.of(context).device.links.listen(_receive);
  }

  /// «Поделиться» присылает ссылку вместе с названием.
  void _receive(String text) {
    final id = text.split(RegExp(r'\s+')).where((part) => part.contains('/')).map(videoIdFrom).nonNulls.firstOrNull;
    if (id != null) return openVideo(context, Video(id: id, title: ''));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Это не ссылка на ролик YouTube')));
  }

  /// Нажатие на вкладку закрывает открытые над ней страницы.
  void _select(int tab) {
    Scope.of(context).pages.currentState?.popUntil((page) => page.isFirst);
    _tab.value = tab;
  }

  @override
  void dispose() {
    unawaited(_links?.cancel());
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = Scope.of(context).pages;
    return Scaffold(
      // Системная кнопка «назад» сначала закрывает страницы над вкладками.
      body: NavigatorPopHandler<Object?>(
        onPopWithResult: (_) => pages.currentState?.maybePop(),
        child: Navigator(
          key: pages,
          onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => _Tabs(tab: _tab)),
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          ValueListenableBuilder(
            valueListenable: _tab,
            builder: (_, tab, _) => NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: _select,
              destinations: const [
                NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Главная'),
                NavigationDestination(icon: Icon(Icons.subscriptions_outlined), label: 'Подписки'),
                NavigationDestination(icon: Icon(Icons.download_outlined), label: 'Скачанное'),
                NavigationDestination(icon: Icon(Icons.account_circle_outlined), label: 'Вы'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tabs extends StatefulWidget {
  const _Tabs({required this.tab});

  final ValueListenable<int> tab;

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> {
  /// Вкладку строим при первом заходе: лишние ленты при запуске не грузим.
  final _opened = <int>{};

  @override
  Widget build(BuildContext context) {
    final feeds = Scope.of(context).feeds;
    final tabs = [
      _FeedTab(title: 'AxrTube', load: feeds.home),
      _FeedTab(title: 'Подписки', load: feeds.subscriptions),
      const DownloadsScreen(),
      const YouScreen(),
    ];
    return ValueListenableBuilder(
      valueListenable: widget.tab,
      builder: (_, current, _) {
        _opened.add(current);
        return IndexedStack(
          index: current,
          children: [for (final (index, tab) in tabs.indexed) _opened.contains(index) ? tab : const SizedBox.shrink()],
        );
      },
    );
  }
}

class _FeedTab extends StatelessWidget {
  const _FeedTab({required this.title, required this.load});

  final String title;
  final LoadPage load;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        IconButton(
          icon: const Icon(Icons.search),
          tooltip: 'Поиск',
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SearchScreen())),
        ),
      ],
    ),
    body: FeedView(load: load),
  );
}
