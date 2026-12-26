import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../downloads/live_part.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import 'marks.dart';
import 'video.dart';
import 'watched.dart';
import 'wording.dart';

/// Карточка боевого режима: текст поверх мелкой обложки, которая растворяется в цвете темы.
/// Высота у всех одинаковая: место под каждую строку занято, даже если YouTube её не прислал.
class CombatCard extends StatelessWidget {
  const CombatCard({required this.video, required this.playing, required this.watched, required this.menu, super.key});

  final Video video;
  final NowPlaying? playing;
  final Watched? watched;
  final Widget menu;

  @override
  Widget build(BuildContext context) {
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
                          child: Text(
                            video.channel.isEmpty ? ' ' : video.channel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
                  if (details.isNotEmpty) Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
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
      style: TextStyle(
        fontSize: 13,
        color: look.secondary,
        // Ореол цвета фона отделяет буквы от пёстрой обложки.
        shadows: hasCover
            ? [Shadow(color: look.background, blurRadius: 6), Shadow(color: look.background, blurRadius: 3)]
            : null,
      ),
      child: Stack(
        children: [
          if (hasCover) Positioned.fill(child: _Cover(links: video.lightCovers)),
          if (playing != null)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: look.accent.withValues(alpha: 0.16),
                  border: Border(left: BorderSide(color: look.accent, width: 5)),
                ),
              ),
            ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 14, 10, 12), child: text),
          if (part == 1) const Positioned.fill(child: _SavedFrame()),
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
        Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: style),
      ],
    );
  }

  Widget _state(Services services, Look look) {
    if (playing case final state?) {
      return Row(
        spacing: 4,
        children: [
          PlayingBars(state: state, color: look.accent, height: 11),
          Text(
            state.short,
            style: TextStyle(color: look.accent, fontWeight: FontWeight.bold),
          ),
        ],
      );
    }
    if (watched == null && services.news.isNew(video.id)) return Text.rich(newMark(look));
    return Text(watched?.label ?? ' ', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]));
  }

  Widget _time(Look look, bool isFinished) => Text(
    video.isLive ? 'ЭФИР' : (video.duration == null ? ' ' : Wording.clock(video.duration!)),
    style: TextStyle(
      fontSize: 22,
      height: 1.27,
      fontWeight: FontWeight.bold,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: isFinished && playing == null ? look.secondary : look.accent,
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
  const _SavedFrame();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Look.cached, width: 1.5),
      ),
    ),
  );
}

/// Обложка слева уходит в фон темы, чтобы текст читался, справа проступает.
class _Cover extends StatelessWidget {
  const _Cover({required this.links});

  final List<Uri> links;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), shade = look.background;
    Color veil(double opacity) => shade.withValues(alpha: opacity);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Picture(links, isCover: true, placeholder: const SizedBox.expand()),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [veil(0.86), veil(0.68), veil(0.34)], stops: const [0, 0.45, 1]),
              ),
            ),
            // Под длительностью темнее: она стоит на самой яркой части картинки.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: const Alignment(0, -0.4),
                  end: Alignment.bottomCenter,
                  colors: [veil(0), veil(0.62)],
                ),
              ),
            ),
            // Зелёное на зелёном: без лишней темноты буквы сливаются с картинкой.
            if (look.hasGreenCovers) ColoredBox(color: veil(0.27)),
          ],
        ),
      ),
    );
  }
}
