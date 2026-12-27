import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/open_video.dart';
import '../app/pages.dart';
import '../app/services.dart';
import '../downloads/downloads_tab.dart';
import '../downloads/overview.dart';
import '../feed/video.dart';
import '../look/glass.dart';
import '../player/mini_player.dart';
import '../shorts/shorts_tab.dart';
import '../youtube/video_link.dart';
import 'home_tab.dart';
import 'subscriptions_tab.dart';
import 'tab_bar.dart';
import 'you_tab.dart';

/// Вкладки, над ними свёрнутый ролик. У каждой вкладки своя стопка страниц.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  late final Services _services = Scope.of(context);
  StreamSubscription<String>? _links;

  /// Вкладку строим при первом заходе: лишние ленты при запуске не грузим.
  final _opened = <AppTab>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _links ??= _services.device.links.listen(_receive);
  }

  /// «Поделиться» присылает ссылку вместе с названием.
  void _receive(String text) {
    final id = text.split(RegExp(r'\s+')).where((part) => part.contains('/')).map(videoIdFrom).nonNulls.firstOrNull;
    if (id != null) return openVideo(context, Video(id: id, title: ''));
    _services.toasts.show('Это не ссылка на ролик YouTube');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _services.library.wokeUp();
      unawaited(_services.neighbours?.refresh());
      _services.air?.refresh();
      unawaited(_services.newsCheck.run());
    }
    // Отложенные записи не должны пропасть вместе с приложением.
    if (state != AppLifecycleState.resumed) _services.calm.flush();
    if (state == AppLifecycleState.paused) {
      _services.air?.refresh();
      unawaited(_services.watchTime.checkpoint());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_links?.cancel());
    super.dispose();
  }

  static Widget _root(AppTab tab) => switch (tab) {
    AppTab.home => const HomeTab(),
    AppTab.shorts => const ShortsTab(),
    AppTab.subscriptions => const SubscriptionsTab(),
    AppTab.downloads => const DownloadsTab(),
    AppTab.you => const YouTab(),
  };

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_services.pages.back()) unawaited(SystemNavigator.pop());
    },
    child: ListenableBuilder(
      listenable: Listenable.merge([_services.pages, _services.settings, _services.playback, _services.library]),
      builder: (context, _) {
        final tabs = AppTab.visible(_services.settings), pages = _services.pages;
        // Боевой режим или настройка убрали открытую вкладку.
        if (!tabs.contains(pages.tab)) pages.tab = AppTab.home;
        final tab = pages.tab;
        _opened
          ..add(tab)
          ..retainAll(tabs);
        final bottom = MediaQuery.paddingOf(context).bottom;
        final hasLine = _services.library.waiting.isNotEmpty;
        final playback = _services.playback, hasVideo = playback.current != null && !playback.isShort;
        final height =
            bottom + BottomTabs.height + (hasLine ? DownloadLine.height : 0) + (hasVideo ? MiniPlayer.height : 0);
        return TabBarHeight(
          height: height,
          child: Material(
            color: Theme.of(context).scaffoldBackgroundColor,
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
                            key: pages.navigators[item],
                            onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => _root(item)),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: height,
                  child: BottomTabs(tabs: tabs, hasVideo: hasVideo, hasLine: hasLine),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
