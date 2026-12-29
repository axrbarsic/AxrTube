import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../feed/feed_view.dart';
import '../feed/marks.dart';
import '../feed/paged_feed.dart';
import '../feed/video.dart';
import '../feed/video_card.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../look/touch_room.dart';
import '../player/playback.dart';
import '../watch/recent.dart';
import 'chrome.dart';

/// Полка на вкладке «Вы»: заголовок, «Все» и первые карточки. В боевом режиме — без обложек.
class YouShelf extends StatelessWidget {
  const YouShelf({
    required this.title,
    required this.feed,
    required this.onAll,
    this.isPlaylists = false,
    this.recent,
    super.key,
  });

  final String title;
  final PagedFeed feed;
  final VoidCallback onAll;
  final bool isPlaylists;

  /// Просмотренное в этом приложении встаёт в историю сразу.
  final Recent? recent;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: TouchRooms(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                  TouchRoom(
                    child: Press(
                      squeezes: false,
                      label: 'Все: $title',
                      onTap: onAll,
                      child: Container(
                        height: 30,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          border: Border.all(color: look.divider),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: const Text('Все', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ListenableBuilder(listenable: Listenable.merge([feed, recent]), builder: (context, _) => _content(context)),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final isCombat = Scope.of(context).settings.combatMode;
    final videos = [
      ...(recent?.into(feed.videos) ?? feed.videos).where((video) => !isCombat || !isPlaylists || video.id != 'LL'),
    ];
    if (videos.isEmpty) return _Note(feed: feed);
    if (!isCombat) {
      return SizedBox(
        height: 158,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: videos.length.clamp(0, 20),
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, index) => _Tile(videos[index]),
        ),
      );
    }
    if (!isPlaylists) {
      return Column(
        children: [
          const Divider(height: 1),
          for (final video in videos.take(3)) VideoCard(video: video, onSelect: () => openCard(context, video)),
        ],
      );
    }
    final lists = videos.take(6).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        spacing: 8,
        children: [
          for (var row = 0; row < lists.length; row += 2)
            Row(
              spacing: 8,
              children: [
                Expanded(child: _CombatList(lists[row])),
                Expanded(child: row + 1 < lists.length ? _CombatList(lists[row + 1]) : const SizedBox.shrink()),
              ],
            ),
        ],
      ),
    );
  }
}

/// Пока список идёт, не загрузился или пуст.
class _Note extends StatelessWidget {
  const _Note({required this.feed});

  final PagedFeed feed;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final text = feed.isLoading
        ? 'Загружаю'
        : feed.problem != null
        ? 'Не удалось загрузить'
        : 'Пока пусто';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        spacing: 10,
        children: [
          Text(text, style: TextStyle(fontSize: 14, color: look.secondary)),
          if (feed.problem != null)
            Press(
              squeezes: false,
              onTap: feed.refresh,
              child: Text(
                'Повторить',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: look.accent),
              ),
            ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.video);

  final Video video;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), watched = Scope.of(context).playback.watched(video);
    return Press(
      onTap: () => openCard(context, video),
      child: SizedBox(
        width: 160,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 90,
                child: ColoredBox(
                  color: look.placeholder,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Picture(video.covers, isCover: true),
                      if (watched != null)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: WatchedBar(part: watched.fraction),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              video.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 4),
            Text(
              video.channel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: look.secondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _CombatList extends StatelessWidget {
  const _CombatList(this.list);

  final Video list;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), isLater = list.id == 'WL';
    return Press(
      onTap: () => openCard(context, list),
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(12)),
        child: Row(
          spacing: 10,
          children: [
            Icon(isLater ? Icons.schedule : Icons.format_list_bulleted, size: 21, color: look.accent),
            Expanded(
              child: Text(
                isLater ? 'Смотреть позже' : list.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, height: 1.15, fontWeight: FontWeight.w500, color: look.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum YouSection {
  history('История'),
  playlists('Плейлисты');

  const YouSection(this.title);
  final String title;
}

/// Полная история или все плейлисты.
class SectionScreen extends StatefulWidget {
  const SectionScreen({required this.section, super.key});

  final YouSection section;

  @override
  State<SectionScreen> createState() => _SectionScreenState();
}

class _SectionScreenState extends State<SectionScreen> {
  late final Services _services = Scope.of(context);
  late final _recent = widget.section == YouSection.history ? _services.recent : null;
  late final _feed = PagedFeed(
    widget.section == YouSection.history ? _services.feeds.history : _services.feeds.playlists,
    shelf: _services.shelf,
    name: () => widget.section.name,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_feed.loadedAt == null && !_feed.isLoading) unawaited(_feed.refresh());
  }

  @override
  void dispose() {
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SubPage(
    title: widget.section.title,
    builder: (context, insets) => ListenableBuilder(
      listenable: Listenable.merge([_feed, _recent, _services.settings]),
      builder: (_, _) => FeedList(
        feed: _feed,
        insets: insets,
        videos: [
          ...(_recent?.into(_feed.videos) ?? _feed.videos).where(
            (video) => _services.settings.showShorts || !video.isShort,
          ),
        ],
      ),
    ),
  );
}
