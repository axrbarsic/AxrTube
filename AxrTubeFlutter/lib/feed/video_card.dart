import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../look/look.dart';
import '../look/picked.dart';
import '../look/press.dart';
import '../look/touch_room.dart';
import '../player/playback.dart';
import 'card_swipe.dart';
import 'combat_banner.dart';
import 'combat_card.dart';
import 'marks.dart';
import 'thumbnail.dart';
import 'video.dart';
import 'video_menu.dart';
import 'watched.dart';
import 'wording.dart';

/// Карточка ролика как в YouTube: крупная или строкой, а в боевом режиме своя.
class VideoCard extends StatelessWidget {
  const VideoCard({required this.video, required this.onSelect, this.isRow = false, this.playlistId, super.key});

  final Video video;
  final VoidCallback onSelect;
  final bool isRow;

  /// Плейлист, в котором стоит карточка.
  final String? playlistId;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context);
    // Источники сообщают обо всём подряд, а карточке важно только своё: из-за чужого она не строится заново.
    return Picked(
      source: Listenable.merge([services.library, services.playback, services.settings, services.news]),
      pick: () => _state(services),
      builder: (context, _) {
        final playing = NowPlaying.of(video, services.playback), watched = services.playback.watched(video);
        final menu = VideoMenu(video: video, playlistId: playlistId);
        if (services.settings.combatMode) {
          return CardSwipe(
            video: video,
            child: Press(
              onTap: onSelect,
              // На белом дымка поверх обложки стирает и картинку, и буквы: там обложка стоит рядом с текстом.
              child: TouchRooms(
                child: services.settings.combatCovers && !Look.of(context).isDark
                    ? CombatBanner(video: video, playing: playing, watched: watched, menu: menu)
                    : CombatCard(video: video, playing: playing, watched: watched, menu: menu),
              ),
            ),
          );
        }
        final body = isRow ? _row(context, playing, watched, menu) : _large(context, playing, watched, menu);
        return Press(
          onTap: onSelect,
          child: TouchRooms(
            child: _PlayingFrame(isOn: playing != null, child: body),
          ),
        );
      },
    );
  }

  /// Всё, от чего зависит вид карточки.
  Object _state(Services services) {
    final library = services.library, settings = services.settings, watched = services.playback.watched(video);
    final part = library.progress(video.id);
    return (
      NowPlaying.of(video, services.playback),
      watched?.fraction,
      watched?.length,
      services.news.isNew(video.id),
      // Проценты карточка узнаёт отдельно, здесь важны начало и конец закачки.
      (part == null, part == 1, library.isActive(video.id), library[video.id]?.size),
      (settings.combatMode, settings.combatCovers),
    );
  }

  Widget _large(BuildContext context, NowPlaying? playing, Watched? watched, Widget menu) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AspectRatio(
        aspectRatio: 16 / 9,
        child: Thumbnail(video: video, playing: playing, watched: watched, isCompact: false),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            CardAvatar(video: video, size: 36, onTap: channelOpener(context, video)),
            Expanded(
              child: _Title(video: video, isPlaying: playing != null, size: 15, lines: 2),
            ),
            menu,
          ],
        ),
      ),
    ],
  );

  Widget _row(BuildContext context, NowPlaying? playing, Watched? watched, Widget menu) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 168,
            height: 94.5,
            child: Thumbnail(video: video, playing: playing, watched: watched, isCompact: true),
          ),
        ),
        Expanded(
          child: _Title(video: video, isPlaying: playing != null, size: 14, lines: 3),
        ),
        menu,
      ],
    ),
  );
}

/// Яркая рамка вокруг карточки ролика, который сейчас в плеере.
class _PlayingFrame extends StatelessWidget {
  const _PlayingFrame({required this.isOn, required this.child});

  final bool isOn;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!isOn) return child;
    final accent = Look.of(context).accent;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: accent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(14)),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent, width: 4),
      ),
      child: child,
    );
  }
}

class _Title extends StatelessWidget {
  const _Title({required this.video, required this.isPlaying, required this.size, required this.lines});

  final Video video;
  final bool isPlaying;
  final double size;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), isNew = Scope.of(context).news.isNew(video.id);
    final about = [video.channel, Wording.details(video)].where((part) => part.isNotEmpty).join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          video.title,
          maxLines: lines,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: size,
            height: 1.2,
            fontWeight: isPlaying ? FontWeight.bold : FontWeight.w500,
            color: isPlaying ? look.accent : look.primary,
          ),
        ),
        Text.rich(
          TextSpan(
            children: [
              if (isNew) newMark(look),
              TextSpan(text: isNew ? ' · $about' : about),
            ],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: look.secondary),
        ),
      ],
    );
  }
}
