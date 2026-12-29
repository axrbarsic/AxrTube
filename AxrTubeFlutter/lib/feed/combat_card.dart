import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../downloads/live_part.dart';
import '../look/halo.dart';
import '../look/look.dart';
import 'combat_cover.dart';
import 'marks.dart';
import 'video.dart';
import 'watched.dart';
import 'wording.dart';

/// Карточка боевого режима: текст поверх мелкой обложки, которая растворяется в цвете темы.
/// В светлой теме белая дымка стирала и картинку, и буквы. Поэтому там карточка с обложкой тёмная, как кадр фильма,
/// скруглена и лежит на белом.
/// Высота у всех одинаковая: место под каждую строку занято, даже если YouTube её не прислал.
class CombatCard extends StatelessWidget {
  const CombatCard({required this.video, required this.playing, required this.watched, required this.menu, super.key});

  final Video video;
  final NowPlaying? playing;
  final Watched? watched;
  final Widget menu;

  static final _night = Look.frame.theme;

  /// Тёмная ли карточка внутри светлой темы.
  static bool isNight(BuildContext context) => !Look.of(context).isDark && Scope.of(context).settings.combatCovers;

  @override
  Widget build(BuildContext context) => isNight(context)
      ? Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: ColoredBox(
              // Видно, пока обложка не пришла: серо-синее не так тяжело на белом, как чёрное.
              color: const Color(0xFF4A5260),
              child: Theme(
                data: _night,
                child: Builder(builder: (context) => _card(context, isInset: true)),
              ),
            ),
          ),
        )
      : _card(context, isInset: false);

  Widget _card(BuildContext context, {required bool isInset}) {
    final services = Scope.of(context), look = Look.of(context), library = services.library;
    final part = library.progress(video.id), hasCover = services.settings.combatCovers;
    final isFinished = watched?.isFinished ?? false, details = Wording.details(video);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Expanded(child: _title(look, isFinished)),
            // Кнопка выше строки текста: место под ней не должно раздвигать карточку.
            SizedBox(width: 32, height: 20, child: OverflowBox(maxHeight: 32, child: menu)),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 10,
          children: [
            CardAvatar(video: video, size: 34, onTap: channelOpener(context, video)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  // Нет просмотров и даты — канал опускается на нижнюю строку, высота та же.
                  if (details.isEmpty) const Text(' '),
                  LayoutBuilder(
                    builder: (context, area) => Row(
                      spacing: 8,
                      children: [
                        Flexible(
                          child: Halo(
                            child: Text(
                              video.channel.isEmpty ? ' ' : video.channel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        if (part != null)
                          SavedBadge(
                            library: library,
                            videoId: video.id,
                            isShort:
                                part == 1 &&
                                SavedBadge.isTight(
                                  context,
                                  video.channel,
                                  size: library[video.id]?.size ?? 0,
                                  width: area.maxWidth,
                                ),
                          ),
                      ],
                    ),
                  ),
                  if (details.isNotEmpty) Halo(child: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [_state(services, look), _time(look, isFinished)],
              ),
            ),
          ],
        ),
      ],
    );
    return DefaultTextStyle.merge(
      style: TextStyle(fontSize: 13, color: look.secondary),
      child: Stack(
        children: [
          if (hasCover) Positioned.fill(child: CombatCover(links: video.lightCovers)),
          if (playing != null)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: look.accent.withValues(alpha: 0.16),
                  border: Border(left: BorderSide(color: look.accent, width: 5)),
                ),
              ),
            ),
          HaloStyle(
            shades: hasCover
                ? [Shadow(color: look.background, blurRadius: 6), Shadow(color: look.background, blurRadius: 3)]
                : const [],
            child: Padding(padding: EdgeInsets.fromLTRB(isInset ? 12 : 16, 14, isInset ? 6 : 10, 12), child: text),
          ),
          if (part == 1) Positioned.fill(child: _SavedFrame(isInset: isInset)),
          Positioned(left: 0, right: 0, bottom: 0, child: _bars(services, look)),
        ],
      ),
    );
  }

  Widget _title(Look look, bool isFinished) {
    final style = TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      color: playing != null
          ? look.accent
          : isFinished
          ? look.secondary
          : look.primary,
    );
    // Вторая пустая строка держит место под длинное название.
    return Stack(
      children: [
        Text('\n', maxLines: 2, style: style),
        Halo(
          child: Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: style),
        ),
      ],
    );
  }

  Widget _state(Services services, Look look) {
    if (playing case final state?) {
      return Row(
        spacing: 4,
        children: [
          PlayingBars(state: state, color: look.accent, height: 11),
          Halo(
            child: Text(
              state.short,
              style: TextStyle(color: look.accent, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      );
    }
    if (watched == null && services.news.isNew(video.id)) return Halo(child: Text.rich(newMark(look)));
    return Halo(
      child: Text(watched?.label ?? ' ', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
    );
  }

  Widget _time(Look look, bool isFinished) => Halo(
    child: Text(
      video.isLive ? 'ЭФИР' : (video.duration == null ? ' ' : Wording.clock(video.duration!)),
      style: TextStyle(
        fontSize: 22,
        height: 1.27,
        fontWeight: FontWeight.bold,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: isFinished && playing == null ? look.secondary : look.accent,
      ),
    ),
  );

  /// Полоса просмотра идёт от края до края и заодно отделяет ролики друг от друга.
  Widget _bars(Services services, Look look) => Column(
    children: [
      LivePart(
        library: services.library,
        videoId: video.id,
        builder: (_, part) => part != null && part > 0 && part < 1 ? SavingBar(part: part) : const SizedBox.shrink(),
      ),
      if (playing != null)
        PlayingBar(playback: services.playback, track: look.track, height: 5)
      else if (watched case final watched?)
        WatchedBar(part: watched.fraction, track: look.track, height: 5)
      else
        SizedBox(
          height: 1,
          width: double.infinity,
          child: ColoredBox(color: look.divider),
        ),
    ],
  );
}

/// Тонкое окаймление скачанного ролика. Снизу проходит полоса просмотра, рамка её не касается.
class _SavedFrame extends StatelessWidget {
  const _SavedFrame({required this.isInset});

  /// У скруглённой карточки рамка идёт вдоль самого края.
  final bool isInset;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      margin: isInset ? const EdgeInsets.fromLTRB(3, 3, 3, 8) : const EdgeInsets.fromLTRB(8, 4, 8, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Look.cached, width: 1.5),
      ),
    ),
  );
}
