import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../downloads/live_part.dart';
import '../look/look.dart';
import 'marks.dart';
import 'thumbnail.dart';
import 'video.dart';
import 'watched.dart';
import 'wording.dart';

/// Карточка боевого режима в светлой теме: светлый баннер, слева обложка целиком, справа описание.
/// Высота у всех одинаковая: место под каждую строку занято, даже если YouTube её не прислал.
class CombatBanner extends StatelessWidget {
  const CombatBanner({
    required this.video,
    required this.playing,
    required this.watched,
    required this.menu,
    super.key,
  });

  final Video video;
  final NowPlaying? playing;
  final Watched? watched;
  final Widget menu;

  static const _corner = 14.0, _edge = 8.0, _bar = 5.0;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), look = Look.of(context), library = services.library;
    final part = library.progress(video.id), isPlaying = playing != null;
    final border = isPlaying
        ? 2.5
        : part == 1
        ? 1.5
        : 0.0;
    final width = (MediaQuery.sizeOf(context).width * 0.36).clamp(108.0, 168.0);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: isPlaying ? Color.alphaBlend(look.accent.withValues(alpha: 0.12), look.chip) : look.chip,
        borderRadius: BorderRadius.circular(_corner),
      ),
      // Играющий и скачанный обведены: первый ярко, второй тонко.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_corner),
        border: isPlaying
            ? Border.all(color: look.accent, width: border)
            : part == 1
            ? Border.all(color: Look.cached, width: border)
            : null,
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.all(_edge),
            child: Row(
              spacing: 10,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(_corner - _edge + 2),
                  child: SizedBox(
                    width: width,
                    height: width * 9 / 16,
                    child: Thumbnail(
                      video: video,
                      playing: playing,
                      watched: watched,
                      isCompact: true,
                      isLight: true,
                      hasBar: false,
                    ),
                  ),
                ),
                Expanded(child: _about(context, services, look, part)),
              ],
            ),
          ),
          // Обводка идёт поверх всего: полосы стоят внутри неё.
          Positioned(left: border, right: border, bottom: border, child: _bars(services, look)),
        ],
      ),
    );
  }

  /// Закачка и просмотренное, от края до края баннера.
  Widget _bars(Services services, Look look) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      LivePart(
        library: services.library,
        videoId: video.id,
        builder: (_, part) => part != null && part > 0 && part < 1 ? SavingBar(part: part) : const SizedBox.shrink(),
      ),
      if (playing != null)
        PlayingBar(playback: services.playback, track: look.track, height: _bar)
      else if (watched case final watched?)
        WatchedBar(part: watched.fraction, track: look.track, height: _bar),
    ],
  );

  Widget _about(BuildContext context, Services services, Look look, double? part) {
    final isNew = watched == null && services.news.isNew(video.id), details = _short(Wording.details(video));
    final title = TextStyle(
      fontSize: 16,
      height: 1.2,
      fontWeight: FontWeight.w600,
      color: playing != null
          ? look.accent
          : (watched?.isFinished ?? false)
          ? look.secondary
          : look.primary,
    );
    return DefaultTextStyle.merge(
      style: TextStyle(fontSize: 13, color: look.secondary),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                // Вторая пустая строка держит место под длинное название.
                child: Stack(
                  children: [
                    Text('\n', maxLines: 2, style: title),
                    Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: title),
                  ],
                ),
              ),
              SizedBox(width: 30, height: 20, child: OverflowBox(maxHeight: 32, maxWidth: 32, child: menu)),
            ],
          ),
          Row(
            spacing: 6,
            children: [
              CardAvatar(video: video, size: 22, onTap: channelOpener(context, video)),
              Expanded(
                child: LayoutBuilder(builder: (context, area) => _channel(context, services, look, part, isNew, area)),
              ),
            ],
          ),
          Text.rich(
            TextSpan(
              children: [
                if (isNew && part != null)
                  TextSpan(
                    text: '● ',
                    style: TextStyle(color: look.accent),
                  ),
                TextSpan(text: details.isEmpty ? ' ' : details),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  /// Рядом с обложкой места мало: без сокращения обрывалась бы дата.
  static String _short(String details) => details.replaceFirst(RegExp('просмотр(ов|а)?'), 'просм.');

  /// Имя канала, а за ним одно важное: скачано ли, новое ли, сколько просмотрено.
  Widget _channel(BuildContext context, Services services, Look look, double? part, bool isNew, BoxConstraints area) =>
      Row(
        spacing: 8,
        children: [
          Expanded(child: Text(video.channel, maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (part != null)
            SavedBadge(
              library: services.library,
              videoId: video.id,
              isShort:
                  part == 1 &&
                  SavedBadge.isTight(
                    context,
                    video.channel,
                    size: services.library[video.id]?.size ?? 0,
                    width: area.maxWidth,
                  ),
            )
          else if (isNew)
            Text.rich(newMark(look))
          else if (watched case final watched? when playing == null)
            Text(watched.label, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
        ],
      );
}
