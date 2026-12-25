import 'dart:async';

import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../home/chrome.dart';
import 'feed_view.dart';
import 'paged_feed.dart';
import 'video.dart';
import 'video_card.dart';

/// Ролики плейлиста. Дальше играют подряд, начиная с выбранного.
class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({required this.id, required this.title, super.key});

  final String id, title;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  late final Services _services = Scope.of(context);
  late final _feed = PagedFeed(({after}) => _services.feeds.playlist(widget.id, after: after), name: () => 'playlist');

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

  void _play(Video video, List<Video> videos) {
    unawaited(_services.playback.open(video, from: videos));
    openPlayer(context);
  }

  @override
  Widget build(BuildContext context) => SubPage(
    title: widget.title,
    builder: (context, insets) => ListenableBuilder(
      listenable: Listenable.merge([_feed, _services.settings]),
      builder: (_, _) {
        final videos = [..._feed.videos.where((video) => _services.settings.showShorts || !video.isShort)];
        return FeedList(
          feed: _feed,
          insets: insets,
          videos: videos,
          isRow: true,
          playlistId: widget.id,
          emptyText: 'В плейлисте нет видео',
          onSelect: (video) => _play(video, videos),
        );
      },
    ),
  );
}

/// Очередь, которую человек собрал сам.
class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final playback = Scope.of(context).playback;
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        final videos = playback.queue.videos;
        return SubPage(
          title: 'Очередь',
          actions: [
            if (videos.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Очистить очередь',
                onPressed: () {
                  playback.editQueue((queue) => queue.clear());
                  Navigator.of(context).pop();
                },
              ),
          ],
          builder: (context, insets) => videos.isEmpty
              ? FeedMessage(text: 'Очередь пуста', button: 'Назад', onPressed: () => Navigator.of(context).pop())
              : ListView.builder(
                  padding: insets,
                  itemCount: videos.length,
                  itemBuilder: (context, index) => VideoCard(
                    key: ValueKey(videos[index].id),
                    video: videos[index],
                    isRow: true,
                    onSelect: () {
                      unawaited(playback.playQueue(index));
                      openPlayer(context);
                    },
                  ),
                ),
        );
      },
    );
  }
}
