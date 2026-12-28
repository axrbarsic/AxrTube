import 'package:flutter/material.dart';

import '../feed/wording.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../tv/axr_mark.dart';
import 'episode.dart';

/// Строка серии. Нажатие включает её сразу, стрелка справа качает впрок.
class EpisodeRow extends StatelessWidget {
  const EpisodeRow({
    required this.episode,
    required this.part,
    required this.isLoading,
    required this.isCurrent,
    required this.watched,
    required this.onPlay,
    required this.onSave,
    required this.onHold,
    this.showsSeason = false,
    super.key,
  });

  static const height = 64.0;

  final Episode episode;

  /// Сколько скачано, от 0 до 1.
  final double part;
  final double? watched;
  final bool isLoading, isCurrent, showsSeason;
  final VoidCallback onPlay, onSave, onHold;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), isSeen = watched == 1, isWhole = part >= 1;
    return Press(
      onTap: onPlay,
      child: Container(
        height: height,
        color: isCurrent ? look.chip : null,
        padding: const EdgeInsets.only(left: 16, right: 6),
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: 40,
              child: episode.number == null
                  ? Icon(Icons.movie_outlined, size: 24, color: look.secondary)
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${episode.number}',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: isCurrent
                              ? AxrMark.red
                              : isSeen
                              ? look.secondary
                              : look.primary,
                        ),
                      ),
                    ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(
                    episode.title.isEmpty ? episode.label : episode.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, color: isSeen ? look.secondary : look.primary),
                  ),
                  Text(
                    _details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: look.secondary),
                  ),
                  if (part > 0 && !isWhole)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      // Скачанное у нас везде синее.
                      child: LinearProgressIndicator(
                        value: part,
                        minHeight: 3,
                        color: Look.cached,
                        backgroundColor: look.track,
                      ),
                    ),
                ],
              ),
            ),
            if (isWhole)
              const SizedBox.square(dimension: 44, child: Icon(Icons.download_done, size: 22, color: Look.cached))
            else if (isLoading)
              IconPress(Icons.pause_circle_outline, label: 'Не качать', color: Look.cached, onTap: onHold)
            else
              IconPress(Icons.download_outlined, label: 'Скачать', color: look.secondary, onTap: onSave),
          ],
        ),
      ),
    );
  }

  String get _details => [
    if (showsSeason && episode.season != null) 'Сезон ${episode.season}',
    if (part > 0 && part < 1)
      '${(part * 100).floor()}% из ${Wording.bytes(episode.file.size)}'
    else
      Wording.bytes(episode.file.size),
    if (watched case final seen?) seen == 1 ? 'просмотрена' : 'начата',
  ].join(' · ');
}
