import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/open_video.dart';
import '../app/pages.dart';
import '../app/services.dart';
import '../downloads/overview.dart';
import '../feed/video.dart';
import '../player/mini_player.dart';
import '../torrents/film_shop.dart';
import '../torrents/series_screen.dart';
import '../torrents/torrent.dart';
import '../watch/last_watched.dart';
import '../youtube/video_link.dart';
import 'tab_bar.dart';
import 'tab_stack.dart';

/// Вкладки, над ними свёрнутый ролик. У каждой вкладки своя стопка страниц.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  late final Services _services = Scope.of(context);
  StreamSubscription<String>? _links;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Телефон не гасит экран, пока приложение открыто: свернули — система снова решает сама.
    unawaited(_services.device.keepScreenOn(isNeeded: true));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _services.films
      ?..onChoose = ((torrent) => _services.pages.open(SeriesScreen(torrent: torrent)))
      ..onShown = () {
        // На телевизоре фильм уже виден, а здесь останется пульт.
        if (mounted && !_services.tv.isOn) openPlayer(context);
      };
    _links ??= _services.device.links.listen(_receive);
  }

  /// «Поделиться» присылает ссылку вместе с названием.
  void _receive(String text) {
    if (_services.films case final films? when FilmShop.isTorrent(text) || Torrent.isFilm(text)) {
      return unawaited(films.take(text));
    }
    final id = text.split(RegExp(r'\s+')).where((part) => part.contains('/')).map(videoIdFrom).nonNulls.firstOrNull;
    if (id != null) return openVideo(context, Video(id: id, title: ''));
    _services.toasts.show('Это не ссылка на ролик YouTube');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _services.library.wokeUp();
      unawaited(_services.neighbours?.refresh());
      _services.tvHold?.look(isBack: true);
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

  @override
  Widget build(BuildContext context) => _shell(_services.recent.last);

  Widget _shell(LastWatched last) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_services.pages.back()) unawaited(SystemNavigator.pop());
    },
    child: ListenableBuilder(
      listenable: Listenable.merge([_services.pages, _services.settings, _services.playback, _services.library, last]),
      builder: (context, _) {
        final tabs = AppTab.visible(_services.settings), pages = _services.pages;
        // Боевой режим или настройка убрали открытую вкладку.
        if (!tabs.contains(pages.tab)) pages.tab = AppTab.home;
        final bottom = MediaQuery.paddingOf(context).bottom;
        final hasLine = _services.library.waiting.isNotEmpty;
        final playback = _services.playback, hasVideo = playback.current != null && !playback.isShort;
        final offers = last.offer != null, hasCard = hasVideo || offers;
        final height =
            bottom + BottomTabs.height + (hasLine ? DownloadLine.height : 0) + (hasCard ? MiniPlayer.height : 0);
        return Material(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Stack(
            children: [
              Positioned.fill(
                child: TabStack(pages: pages, tabs: tabs, bottom: height),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: height,
                child: BottomTabs(tabs: tabs, hasVideo: hasVideo, offers: offers, hasLine: hasLine),
              ),
            ],
          ),
        );
      },
    ),
  );
}
