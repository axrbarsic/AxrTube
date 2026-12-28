import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/open_video.dart';
import '../app/pages.dart';
import '../app/services.dart';
import '../feed/video.dart';
import '../home/search_screen.dart';
import '../home/tab_stack.dart';
import '../look/look.dart';
import '../player/mini_player.dart';
import '../player/playback.dart';
import '../torrents/film_shop.dart';
import '../torrents/series_screen.dart';
import '../torrents/torrent.dart';
import '../youtube/video_link.dart';
import 'mac_keys.dart';
import 'mac_link.dart';
import 'side_bar.dart';

/// Окно на Mac: меню сбоку, ролики сеткой, внизу свёрнутый ролик.
class MacShell extends StatefulWidget {
  const MacShell({super.key});

  @override
  State<MacShell> createState() => _MacShellState();
}

class _MacShellState extends State<MacShell> with WidgetsBindingObserver {
  late final Services _services = Scope.of(context);
  late final Playback _playback = _services.playback;
  StreamSubscription<String>? _gifts;
  String? _film;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_key);
  }

  bool? _isDark;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isDark = Look.of(context).isDark;
    if (isDark != _isDark) unawaited(const MacLink().setDark(isOn: _isDark = isDark));
    if (_gifts != null) return;
    _gifts = const MacLink().gifts.listen(_receive);
    _playback.addListener(_filmOpened);
    _services.films?.onChoose = (torrent) => _services.pages.open(SeriesScreen(torrent: torrent));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_key);
    _playback.removeListener(_filmOpened);
    unawaited(_gifts?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_services.finder?.refresh());
      unawaited(_services.newsCheck.run());
    } else {
      // Отложенные записи не должны пропасть вместе с приложением.
      _services.calm.flush();
    }
    if (state == AppLifecycleState.paused) unawaited(_services.watchTime.checkpoint());
  }

  /// В окно бросили файл или ссылку, либо открыли их из Finder и браузера.
  void _receive(String gift) {
    final text = gift.trim(), id = videoIdFrom(text);
    if (id != null && !FilmShop.isTorrent(text) && !Torrent.isFilm(text)) {
      return openVideo(context, Video(id: id, title: ''));
    }
    unawaited(_services.films?.take(text));
  }

  /// Фильм открывают из разных мест: из списка, из Finder, по ссылке. Смотреть его хотят сразу.
  void _filmOpened() {
    final id = _playback.current?.id;
    if (id == _film) return;
    _film = id;
    if (id != null && _playback.isFilm && !_services.isPlayerOpen) openPlayer(context);
  }

  bool _key(KeyEvent event) {
    final wish = MacKeys.read(event);
    if (wish == null) return false;
    final hasVideo = _playback.current != null;
    switch (wish) {
      case MacWish.play when hasVideo:
        unawaited(_playback.toggle());
      case MacWish.back when hasVideo:
        unawaited(_playback.skip(-MacKeys.step));
      case MacWish.forward when hasVideo:
        unawaited(_playback.skip(MacKeys.step));
      case MacWish.next when hasVideo:
        unawaited(_playback.next());
      case MacWish.search:
        if (_services.isPlayerOpen) Navigator.of(context, rootNavigator: true).pop();
        _services.pages.open(const SearchScreen());
      case MacWish.leave when !_services.isPlayerOpen:
        return _services.pages.back();
      default:
        return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Look.of(context).background,
    child: ListenableBuilder(
      listenable: Listenable.merge([_services.pages, _playback]),
      builder: (context, _) {
        final hasVideo = _playback.current != null, tab = _services.pages.tab;
        if (!AppTab.desk.contains(tab)) _services.pages.tab = AppTab.home;
        return Row(
          children: [
            const SideBar(),
            Expanded(
              child: Column(
                children: [
                  Expanded(
                    child: ClipRect(
                      // Верх окна занят невидимой полосой, за которую его таскают: под ней ничего не нажать.
                      child: MediaQuery(
                        data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 24)),
                        child: TabStack(pages: _services.pages, tabs: AppTab.desk, bottom: 0),
                      ),
                    ),
                  ),
                  if (hasVideo) const MiniPlayer(),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
