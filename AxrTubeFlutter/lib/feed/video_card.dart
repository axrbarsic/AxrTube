import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../player/playback.dart';
import 'card_swipe.dart';
import 'combat_card.dart';
import 'marks.dart';
import 'video.dart';
import 'video_menu.dart';
import 'watched.dart';
import 'wording.dart';

/// Карточка ролика как в YouTube: крупная или строкой, а в боевом режиме своя.
class VideoCard extends StatelessWidget {
  const VideoCard({
    required this.video,
    required this.onSelect,
    this.isRow = false,
    this.playlistId,
    this.onHide,
    super.key,
  });

  final Video video;
  final VoidCallback onSelect;
  final bool isRow;

  /// Плейлист, в котором стоит карточка.
  final String? playlistId;

  /// Убирает карточку из ленты после «Не интересует».
  final VoidCallback? onHide;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([services.library, services.playback, services.settings, services.news]),
      builder: (context, _) {
        final playing = NowPlaying.of(video, services.playback), watched = services.playback.watched(video);
        final menu = VideoMenu(video: video, playlistId: playlistId, onHide: onHide);
        if (services.settings.combatMode) {
          return CardSwipe(
            video: video,
            child: Press(
              onTap: onSelect,
              child: CombatCard(video: video, playing: playing, watched: watched, menu: menu),
            ),
          );
        }
        final body = isRow ? _row(context, playing, watched, menu) : _large(context, playing, watched, menu);
        return Press(
          onTap: onSelect,
          child: _PlayingFrame(isOn: playing != null, child: body),
        );
      },
    );
  }

  Widget _large(BuildContext context, NowPlaying? playing, Watched? watched, Widget menu) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AspectRatio(
        aspectRatio: 16 / 9,
        child: _Thumbnail(video: video, playing: playing, watched: watched, isCompact: false),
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
            child: _Thumbnail(video: video, playing: playing, watched: watched, isCompact: true),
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

/// Обложка с длительностью и полоской просмотренного.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.video, required this.playing, required this.watched, required this.isCompact});

  final Video video;
  final NowPlaying? playing;
  final Watched? watched;
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final (mark, color) = switch (video) {
      Video(isLive: true) => ('В ЭФИРЕ', Look.liveRed),
      Video(:final duration?) => (Wording.clock(duration), const Color(0xCC000000)),
      _ => (null, null),
    };
    return ColoredBox(
      color: Look.of(context).placeholder,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Picture(video.covers, isCover: true),
          if (playing case final state?) PlayingCover(state: state, isCompact: isCompact),
          if (mark != null)
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                margin: const EdgeInsets.all(6),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                child: Text(
                  mark,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: playing != null
                ? PlayingBar(playback: Scope.of(context).playback)
                : (watched == null ? null : WatchedBar(part: watched!.fraction)),
          ),
        ],
      ),
    );
  }
}
