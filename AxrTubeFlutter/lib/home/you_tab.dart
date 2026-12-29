import 'dart:async';

import 'package:flutter/material.dart';

import '../account/sign_in_screen.dart';
import '../app/pages.dart';
import '../app/services.dart';
import '../channel/channels_screen.dart';
import '../downloads/saved_screen.dart';
import '../feed/paged_feed.dart';
import '../feed/playlist_screen.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../parcels/parcels_screen.dart';
import '../rss/rss_screen.dart';
import '../settings/storage_screen.dart';
import '../storage/room_card.dart';
import '../torrents/films_screen.dart';
import '../web/web_screen.dart';
import 'chrome.dart';
import 'tab_scroll.dart';
import 'you_shelves.dart';

/// Вкладка «Вы»: аккаунт, полки «История» и «Плейлисты», ниже строки.
class YouTab extends StatefulWidget {
  const YouTab({super.key});

  @override
  State<YouTab> createState() => _YouTabState();
}

class _YouTabState extends State<YouTab> with TabScroll {
  late final Services _services = Scope.of(context);
  late final _history = PagedFeed(_services.feeds.history, shelf: _services.shelf, name: () => 'history');
  late final _playlists = PagedFeed(_services.feeds.playlists, shelf: _services.shelf, name: () => 'playlists');
  late bool _wasSignedIn = _services.account.isSignedIn;
  bool _isLoaded = false;

  /// Чаще спрашивать YouTube незачем: своё просмотренное видно и так.
  static const _fresh = Duration(minutes: 2);

  @override
  AppTab get tab => AppTab.you;

  @override
  Future<void> reload() async {
    if (!_services.account.isSignedIn) return;
    if (!_services.settings.keepsHistory) _services.shelf.forget('history');
    await Future.wait([if (_services.settings.keepsHistory) _refreshHistory(), _playlists.refresh()]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isLoaded) return;
    _isLoaded = true;
    _services.account.addListener(_accountChanged);
    _services.pages.addListener(_shown);
    unawaited(reload());
  }

  Future<void> _refreshHistory() async {
    await _history.refresh();
    if (mounted && _history.problem == null) _services.recent.check(_history.videos);
  }

  /// Вернулись на вкладку: пока её не было видно, историю могли пополнить и другие устройства.
  void _shown() {
    final loaded = _history.loadedAt;
    if (_services.pages.tab != tab || !_services.account.isSignedIn || !_services.settings.keepsHistory) return;
    if (_history.isLoading || loaded != null && DateTime.now().difference(loaded) < _fresh) return;
    unawaited(_refreshHistory());
  }

  void _accountChanged() {
    if (_wasSignedIn == _services.account.isSignedIn) return;
    _wasSignedIn = _services.account.isSignedIn;
    _history.clear();
    _playlists.clear();
    unawaited(reload());
  }

  @override
  void dispose() {
    _services.account.removeListener(_accountChanged);
    _services.pages.removeListener(_shown);
    _history.dispose();
    _playlists.dispose();
    super.dispose();
  }

  void _open(Widget screen) => _services.pages.open(screen);

  @override
  Widget build(BuildContext context) => TabPage(
    showsSettings: true,
    builder: (context, insets) => RefreshIndicator(
      onRefresh: reload,
      edgeOffset: insets.top,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          _services.account,
          _services.profile,
          _services.settings,
          _services.library,
          _services.playback,
        ]),
        builder: (context, _) {
          final isSignedIn = _services.account.isSignedIn;
          final saved = _services.library.saved.length + _services.library.waiting.length;
          final queued = _services.playback.queue.videos.length;
          return ListView(
            controller: scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: insets,
            children: [
              if (isSignedIn) _Me(services: _services) else const _Guest(),
              if (isSignedIn) ...[
                if (_services.settings.keepsHistory)
                  YouShelf(
                    title: 'История',
                    feed: _history,
                    recent: _services.recent,
                    onAll: () => _open(const SectionScreen(section: YouSection.history)),
                  ),
                YouShelf(
                  title: 'Плейлисты',
                  feed: _playlists,
                  isPlaylists: true,
                  onAll: () => _open(const SectionScreen(section: YouSection.playlists)),
                ),
                _row(
                  Icons.thumb_up_outlined,
                  'Понравившиеся',
                  () => _open(const PlaylistScreen(id: 'LL', title: 'Понравившиеся')),
                ),
              ],
              _row(Icons.people_outline, 'Все подписки', () => _open(const ChannelsScreen())),
              const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Divider(height: 1)),
              if (!_services.isDesk)
                _row(Icons.bookmark_outline, 'Сохранённое', () => _open(const SavedScreen()), count: saved),
              _row(Icons.playlist_play, 'Очередь', () => _open(const QueueScreen()), count: queued),
              if (_services.films != null && !_services.isDesk)
                _row(Icons.movie_outlined, 'Фильмы и торренты', () => _open(const FilmsScreen())),
              if (_services.films != null && hasBrowser)
                _row(Icons.language, 'Браузер', () => _open(const WebScreen())),
              if (_services.parcels != null)
                _row(Icons.swap_vert, 'Передача файлов', () => _open(const ParcelsScreen())),
              _row(Icons.rss_feed, 'RSS-ленты', () => _open(const RssScreen())),
              if (!_services.isDesk) RoomCard(onTap: () => _open(const StorageScreen())),
            ],
          );
        },
      ),
    ),
  );

  Widget _row(IconData icon, String title, VoidCallback action, {int count = 0}) {
    final look = Look.of(context);
    return Press(
      onTap: action,
      child: SizedBox(
        height: 50,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              SizedBox(width: 26, child: Icon(icon, size: 24, color: look.primary)),
              const SizedBox(width: 22),
              Expanded(
                child: Text(title, style: TextStyle(fontSize: 16, color: look.primary)),
              ),
              if (count > 0) Text('$count', style: TextStyle(fontSize: 14, color: look.secondary)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Me extends StatelessWidget {
  const _Me({required this.services});

  final Services services;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: Row(
      spacing: 14,
      children: [
        Avatar(title: services.profile.name, size: 72, link: services.profile.picture),
        Expanded(
          child: Text(services.profile.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        ),
      ],
    ),
  );
}

class _Guest extends StatelessWidget {
  const _Guest();

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            spacing: 14,
            children: [
              // У знака на iPhone своя строка ниже рисунка: он немного выступает за неё.
              SizedBox(
                width: 62,
                height: 48,
                child: OverflowBox(
                  maxWidth: 80,
                  maxHeight: 80,
                  child: Icon(Icons.account_circle, size: 77, color: look.secondary),
                ),
              ),
              const Expanded(
                child: Text('Вы не вошли в аккаунт', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          Text(
            'Войдите, чтобы видеть историю, плейлисты и рекомендации',
            style: TextStyle(fontSize: 14, color: look.secondary),
          ),
          Press(
            squeezes: false,
            onTap: () => openSignIn(context),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                border: Border.all(color: look.divider),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Icon(Icons.account_circle_outlined, size: 16.8, color: look.accent),
                  Text(
                    'Войти',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: look.accent),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
