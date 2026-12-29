import 'package:flutter/material.dart';

import '../app/services.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import 'marks.dart';
import 'video.dart';
import 'watched.dart';
import 'wording.dart';

/// Обложка с длительностью и полоской просмотренного.
class Thumbnail extends StatelessWidget {
  const Thumbnail({
    required this.video,
    required this.playing,
    required this.watched,
    required this.isCompact,
    this.isLight = false,
    this.hasBar = true,
    super.key,
  });

  final Video video;
  final NowPlaying? playing;
  final Watched? watched;
  final bool isCompact;

  /// Мелкая обложка: в боевом режиме каждый килобайт на счету.
  final bool isLight;

  /// Полоска просмотренного. В баннере она своя, во всю его ширину.
  final bool hasBar;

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
          Picture(isLight ? video.lightCovers : video.covers, isCover: true),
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
            child: !hasBar
                ? null
                : playing != null
                ? PlayingBar(playback: Scope.of(context).playback)
                : (watched == null ? null : WatchedBar(part: watched!.fraction)),
          ),
        ],
      ),
    );
  }
}
