import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../feed/feed_view.dart';
import '../feed/paged_feed.dart';
import '../feed/video.dart';
import '../home/chrome.dart';
import '../look/look.dart';
import '../shorts/shorts_pager.dart';
import '../shorts/shorts_shelf.dart';
import 'channel.dart';
import 'channel_header.dart';

/// Страница канала: шапка и ролики, новые сверху.
class ChannelScreen extends StatefulWidget {
  const ChannelScreen({required this.id, required this.title, super.key});

  final String id, title;

  @override
  State<ChannelScreen> createState() => _ChannelScreenState();
}

class _ChannelScreenState extends State<ChannelScreen> {
  late final Services _services = Scope.of(context);
  late final _videos = PagedFeed(_load, name: () => 'channel'),
      _shorts = PagedFeed(_loadShorts, name: () => 'channel-shorts');
  Channel? _channel;
  bool _isShorts = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_videos.loadedAt == null && !_videos.isLoading) unawaited(_videos.refresh());
  }

  Future<VideoPage> _load({String? after}) async {
    if (after != null) return _named(await _services.channels.more(after));
    final (channel, page) = await _services.channels.open(widget.id);
    _services.followed.meet(widget.id, channel.id);
    if (mounted) setState(() => _channel = channel);
    return _named(page);
  }

  Future<VideoPage> _loadShorts({String? after}) async {
    if (after == null) return _named(await _services.channels.shorts(widget.id));
    final page = await _services.channels.more(after);
    return _named(VideoPage([for (final video in page.videos) video.asShort], next: page.next));
  }

  /// На странице канала его названия в карточках нет, а очереди и закачкам оно нужно.
  VideoPage _named(VideoPage page) => VideoPage([
    for (final video in page.videos)
      video.channel.isEmpty ? video.of(_channel?.id ?? widget.id, _channel?.title ?? widget.title) : video,
  ], next: page.next);

  void _select(bool isShorts) {
    setState(() => _isShorts = isShorts);
    if (isShorts && _shorts.loadedAt == null) unawaited(_shorts.refresh());
  }

  @override
  void dispose() {
    _videos.dispose();
    _shorts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SubPage(
    title: _channel?.title ?? (widget.title.isEmpty ? 'Канал' : widget.title),
    actions: [if (_channel case final channel?) _menu(channel)],
    builder: (context, insets) => ListenableBuilder(
      listenable: Listenable.merge([_videos, _shorts, _services.settings]),
      builder: (_, _) {
        final showsShorts = _services.settings.showShorts, isShorts = _isShorts && showsShorts;
        final header = [
          if (_channel case final channel?) ...[
            ChannelHeader(channel: channel, video: _videos.videos.firstOrNull?.id),
            if (showsShorts) ChannelTabs(isShorts: isShorts, onSelect: _select),
          ],
        ];
        final videos = [..._videos.videos.where((video) => showsShorts || !video.isShort)];
        return FeedList(
          feed: isShorts ? _shorts : _videos,
          insets: insets,
          header: header,
          videos: isShorts ? const [] : videos,
          shelf: isShorts && _shorts.videos.isNotEmpty ? _grid() : null,
          emptyText: 'На канале пока нет видео',
        );
      },
    ),
  );

  Widget _grid() => LayoutBuilder(
    builder: (context, size) {
      final videos = _shorts.videos, width = (size.maxWidth - 4) / 3;
      return Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          for (final video in videos)
            SizedBox(
              width: width,
              height: width * 16 / 9,
              child: ShortTile(video: video, isSmall: true, onTap: () => openShorts(context, videos, video)),
            ),
        ],
      );
    },
  );

  Widget _menu(Channel channel) {
    final settings = _services.settings, isOff = settings.sponsorExceptions.containsKey(channel.id);
    return PopupMenuButton<void>(
      tooltip: 'Ещё',
      icon: const Icon(Icons.more_horiz),
      color: Look.of(context).elevated,
      itemBuilder: (_) => [
        CheckedPopupMenuItem(
          checked: !isOff,
          onTap: () => settings.setSponsorException(channel.id, isOff ? null : channel.title),
          child: const Text('Пропускать рекламные вставки'),
        ),
      ],
    );
  }
}
