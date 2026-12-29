import 'package:flutter/material.dart';

import '../app/pages.dart';
import '../app/services.dart';
import '../home/chrome.dart';
import '../home/tab_scroll.dart';
import '../look/look.dart';
import '../parcels/parcels_screen.dart';
import '../rss/rss_screen.dart';
import '../settings/storage_screen.dart';
import '../storage/room_card.dart';
import '../torrents/films_screen.dart';
import '../web/web_screen.dart';
import 'axr_sections.dart';
import 'axr_tiles.dart';

/// Вкладка «AXR»: всё, чего нет в обычном YouTube, в одном месте.
class AxrTab extends StatefulWidget {
  const AxrTab({super.key});

  @override
  State<AxrTab> createState() => _AxrTabState();
}

class _AxrTabState extends State<AxrTab> with TabScroll {
  late final Services _services = Scope.of(context);

  @override
  AppTab get tab => AppTab.axr;

  /// Обновлять нечего: всё на странице и так живое.
  @override
  Future<void> reload() async {}

  void _open(Widget screen) => _services.pages.open(screen);

  @override
  Widget build(BuildContext context) => TabPage(
    builder: (context, insets) => ListenableBuilder(
      listenable: Listenable.merge([_services.settings, _services.library, _services.saves]),
      builder: (context, _) => ListView(
        controller: scroll,
        padding: insets.copyWith(bottom: insets.bottom + 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Text(
              'Наше',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Look.of(context).primary),
            ),
          ),
          AxrTiles(
            tiles: [
              if (_services.films != null)
                AxrTile(
                  icon: Icons.movie_outlined,
                  title: 'Фильмы',
                  note: 'Торренты и свои файлы',
                  onTap: () => _open(const FilmsScreen()),
                ),
              if (_services.films != null && hasBrowser)
                AxrTile(
                  icon: Icons.language,
                  title: 'Браузер',
                  note: 'Трекеры и любые сайты',
                  onTap: () => _open(const WebScreen()),
                ),
              if (_services.parcels != null)
                AxrTile(
                  icon: Icons.swap_vert,
                  title: 'Передача файлов',
                  note: 'iPhone, Android и Mac',
                  onTap: () => _open(const ParcelsScreen()),
                ),
              AxrTile(
                icon: Icons.rss_feed,
                title: 'RSS-ленты',
                note: 'Каналы без аккаунта',
                onTap: () => _open(const RssScreen()),
              ),
            ],
          ),
          TvTile(services: _services),
          CombatSection(services: _services),
          EffectsSection(services: _services),
          FeedSection(services: _services),
          SavedSection(services: _services),
          RoomCard(onTap: () => _open(const StorageScreen())),
        ],
      ),
    ),
  );
}
