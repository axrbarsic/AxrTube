import 'dart:async';

import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../feed/video_card.dart';
import '../feed/wording.dart';
import '../look/capsule.dart';
import '../look/glow.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../look/touch_room.dart';
import '../transcript/spoken_view.dart';
import 'watch_actions.dart';
import 'watch_model.dart';

/// Всё, что под плеером: название, канал, кнопки, комментарии и похожие ролики.
class WatchDetails extends StatelessWidget {
  const WatchDetails({
    required this.model,
    required this.onDescription,
    required this.onComments,
    required this.onSpoken,
    this.isCovered = false,
    this.isTight = false,
    this.showsRelated = true,
    super.key,
  });

  final WatchModel model;
  final VoidCallback onDescription, onComments, onSpoken;

  /// Стенограмма раскрыта на весь экран поверх страницы.
  final bool isCovered;

  /// Экран невысокий: всё немного поджимается, чтобы стенограмма поместилась целиком.
  final bool isTight;

  /// Похожие ролики здесь же, а не сбоку.
  final bool showsRelated;

  /// Ниже этого в стенограмме не видно и трёх строк: тогда пусть страница прокручивается.
  static const _lowest = 160.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final services = Scope.of(context), video = model.video;
      if (video == null) return const SizedBox.shrink();
      final settings = services.settings, related = services.playback.page?.related ?? const [];
      return CustomScrollView(
        key: ValueKey(video.id),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _title(context),
                _channel(context),
                WatchActions(model: model, isTight: isTight),
                _comments(context),
              ],
            ),
          ),
          // Бегущая стенограмма занимает всё свободное место под кнопками.
          if (settings.combatMode && settings.spokenTranscript)
            SliverLayoutBuilder(
              builder: (_, place) {
                final edge = MediaQuery.viewPaddingOf(context).bottom;
                final free = place.viewportMainAxisExtent - place.precedingScrollExtent - edge;
                return SliverToBoxAdapter(
                  child: Container(
                    height: free < _lowest ? _lowest : free,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: SpokenView(onToggle: onSpoken, isCovered: isCovered),
                  ),
                );
              },
            ),
          if (showsRelated)
            SliverList.builder(
              itemCount: related.length,
              itemBuilder: (_, index) => VideoCard(
                key: ValueKey(related[index].id),
                video: related[index],
                onSelect: () => unawaited(services.playback.open(related[index])),
              ),
            ),
          SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom)),
        ],
      );
    },
  );

  Widget _title(BuildContext context) {
    final look = Look.of(context), video = model.video!, page = Scope.of(context).playback.page;
    final views = page?.views ?? video.views, date = Wording.published(video.published ?? page?.published ?? '');
    return Press(
      onTap: onDescription,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(12, isTight ? 8 : 12, 12, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Text(
              video.title,
              maxLines: isTight ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 18, height: 1.2, fontWeight: FontWeight.bold, color: look.primary),
            ),
            Text.rich(
              TextSpan(
                text: [if (views != null) Wording.views(views), if (date.isNotEmpty) date].join('  '),
                children: [
                  TextSpan(
                    text: '  ...ещё',
                    style: TextStyle(fontWeight: FontWeight.w600, color: look.primary),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: look.secondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _channel(BuildContext context) {
    final services = Scope.of(context), look = Look.of(context), page = services.playback.page, id = model.channelId;
    return TouchRooms(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: isTight ? 8 : 12),
        child: Row(
          spacing: 10,
          children: [
            Expanded(
              child: Press(
                onTap: id == null ? null : () => openChannel(context, id, model.channel),
                child: Row(
                  spacing: 10,
                  children: [
                    Avatar(title: model.channel, size: 36, link: page?.picture ?? services.avatars[id]),
                    Flexible(
                      child: Text(
                        model.channel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: look.primary),
                      ),
                    ),
                    // При крупном шрифте всё не помещается, а имя канала важнее числа.
                    if (page?.shortSubscribers case final count? when MediaQuery.textScalerOf(context).scale(10) < 12.5)
                      Text(count, style: TextStyle(fontSize: 12, color: look.secondary)),
                  ],
                ),
              ),
            ),
            GlowFlash(
              tint: Glow.red,
              isOn: services.settings.brightEffects && model.isSubscribed == false,
              child: SubscribeButton(isOn: model.isSubscribed, onTap: id == null ? null : model.toggleSubscription),
            ),
          ],
        ),
      ),
    );
  }

  Widget _comments(BuildContext context) {
    final look = Look.of(context);
    return Press(
      onTap: onComments,
      child: Container(
        margin: EdgeInsets.fromLTRB(12, 0, 12, isTight ? 8 : 16),
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: isTight ? 8 : 12),
        decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Комментарии',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: look.primary),
              ),
            ),
            Icon(Icons.unfold_more, size: 14.4, color: look.secondary),
          ],
        ),
      ),
    );
  }
}
