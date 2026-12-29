import 'dart:async';

import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../look/look.dart';
import '../journal/journal.dart';
import 'paged_feed.dart';
import 'video.dart';

/// Кнопка «⋮» на карточке с действиями YouTube.
class VideoMenu extends StatelessWidget {
  const VideoMenu({required this.video, this.playlistId, this.tint, super.key});

  final Video video;
  final String? playlistId;

  /// Цвет кнопки, когда карточка темнее самой темы.
  final Color? tint;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 32,
    child: PopupMenuButton<VoidCallback>(
      padding: EdgeInsets.zero,
      tooltip: 'Действия',
      color: Look.of(context).elevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      icon: Icon(Icons.more_vert, size: 20, color: tint ?? Look.of(context).primary),
      onSelected: (action) => action(),
      itemBuilder: _items,
    ),
  );

  List<PopupMenuEntry<VoidCallback>> _items(BuildContext context) {
    final services = Scope.of(context), saves = services.saves, look = Look.of(context);
    PopupMenuItem<VoidCallback> item(IconData icon, String title, VoidCallback action, {bool isDangerous = false}) {
      final color = isDangerous ? const Color(0xFFFF453A) : look.primary;
      return PopupMenuItem(
        value: action,
        child: Row(
          spacing: 14,
          children: [
            Expanded(
              child: Text(title, style: TextStyle(fontSize: 16, color: color)),
            ),
            Icon(icon, size: 21, color: color),
          ],
        ),
      );
    }

    return [
      item(Icons.playlist_add, 'Добавить в очередь', () {
        if (!services.playback.enqueue(video)) services.toasts.show('Очередь заполнена');
      }),
      if (services.isDesk)
        ...[]
      else if (saves.isSaved(video.id) || playlistId == 'WL')
        item(
          Icons.bookmark_remove_outlined,
          'Удалить из сохранённого',
          () => unawaited(saves.remove(video.id)),
          isDangerous: true,
        )
      else ...[
        item(Icons.bookmark_outline, 'Сохранить', () => unawaited(saves.save(video))),
        item(Icons.headphones, 'Сохранить только звук', () {
          // Боевой режим качает только на телефон, ничего не меняя в аккаунте.
          services.settings.combatMode ? saves.download(video) : unawaited(saves.save(video, isSoundOnly: true));
        }),
      ],
      if (services.library.isNews(video.id))
        item(Icons.delete_outline, 'Удалить с телефона', () => saves.removeLocal(video.id), isDangerous: true),
      item(Icons.ios_share, 'Поделиться', () => unawaited(services.device.share('${video.link}'))),
      if (channelOpener(context, video) case final open?) item(Icons.account_box_outlined, 'Перейти на канал', open),
      if (video.channelId case final id? when services.fresh.isOn && services.followed.contains(id) == true)
        services.fresh.isSkipped(id)
            ? item(Icons.arrow_circle_down, 'Качать новинки канала', () => services.fresh.skip(id, null))
            : item(Icons.do_not_disturb_alt, 'Не качать новинки канала', () => services.fresh.skip(id, video.channel)),
      if (services.account.isSignedIn) ...[
        const PopupMenuDivider(),
        item(Icons.block, 'Не интересует', () => unawaited(_dislike(services)), isDangerous: true),
      ],
    ];
  }

  /// Ролик исчезает из ленты сразу, даже если отзыв до YouTube не дошёл.
  Future<void> _dislike(Services services) async {
    PagedFeed.hide(video.id);
    services.recent.forget(video.id);
    try {
      await services.feeds.dislikeTopic(video.id);
    } on Exception catch (error) {
      const AppLog('Feed').notice('Отзыв не отправлен: $error');
    }
  }
}
