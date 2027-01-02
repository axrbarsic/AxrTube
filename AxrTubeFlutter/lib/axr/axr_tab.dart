import 'package:flutter/material.dart';

import '../app/pages.dart';
import '../app/services.dart';
import '../home/chrome.dart';
import '../home/tab_scroll.dart';
import '../look/look.dart';
import '../parcels/parcels_screen.dart';
import '../settings/storage_screen.dart';
import '../sight/room_screen.dart';
import '../speech/speech_screen.dart';
import '../storage/room_card.dart';
import '../tale/tale_screen.dart';
import '../talk/talk_screen.dart';
import '../torrents/films_screen.dart';
import '../update/update_card.dart';
import '../web/web_screen.dart';
import 'axr_settings.dart';
import 'axr_tiles.dart';

/// Вкладка «AXR»: входы во всё, чего нет в обычном YouTube. Телевизор подключает знак AXR вверху экрана.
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
    builder: (context, insets) => ListView(
      controller: scroll,
      padding: insets.copyWith(bottom: insets.bottom + 16),
      children: [
        if (_services.update case final update?) UpdateCard(update),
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
                note: 'Любое видео — на телевизор',
                onTap: () => _open(const WebScreen()),
              ),
            if (_services.parcels != null)
              AxrTile(
                icon: Icons.swap_vert,
                title: 'Передача файлов',
                note: 'iPhone, Android и Mac',
                onTap: () => _open(const ParcelsScreen()),
              ),
            if (_services.dub != null)
              AxrTile(
                icon: Icons.record_voice_over_outlined,
                title: 'Голос и перевод',
                note: 'Настройки и нейросети',
                onTap: () => _open(const SpeechScreen()),
              ),
            if (_services.talk != null)
              AxrTile(
                icon: Icons.translate,
                title: 'Переводчик',
                note: 'Слушает и переводит',
                onTap: () => _open(const TalkScreen()),
              ),
            if (_services.tale != null)
              AxrTile(
                icon: Icons.subtitles_outlined,
                title: 'Текст в видео',
                note: 'Озвучит и переведёт',
                onTap: () => _open(const TaleScreen()),
              ),
            if (_services.dub?.packs.sight != null)
              AxrTile(
                icon: Icons.view_in_ar_outlined,
                title: 'Матрица',
                note: 'Комната через камеру',
                onTap: () => openRoom(context),
              ),
            AxrTile(
              icon: Icons.tune,
              title: 'Настройки AXR',
              note: 'Вид и загрузки',
              onTap: () => _open(const AxrSettingsScreen()),
            ),
          ],
        ),
        RoomCard(onTap: () => _open(const StorageScreen())),
      ],
    ),
  );
}
