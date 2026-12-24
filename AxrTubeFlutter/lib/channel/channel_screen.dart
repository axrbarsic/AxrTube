import 'package:flutter/material.dart';

import '../app/look.dart';
import '../app/services.dart';
import '../feed/feed_view.dart';
import '../feed/video.dart';
import 'channel.dart';

void openChannel(BuildContext context, String id, String title) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => ChannelScreen(id: id, title: title),
  ),
);

/// Страница канала: шапка и ролики от новых к старым.
class ChannelScreen extends StatefulWidget {
  const ChannelScreen({required this.id, required this.title, super.key});

  final String id, title;

  @override
  State<ChannelScreen> createState() => _ChannelScreenState();
}

class _ChannelScreenState extends State<ChannelScreen> {
  Channel? _channel;

  Future<VideoPage> _load({String? after}) async {
    final channels = Scope.of(context).channels;
    if (after != null) return channels.more(after);
    final (channel, page) = await channels.open(widget.id);
    if (mounted) setState(() => _channel = channel);
    // На странице канала его названия в карточках нет, а очереди и закачкам оно нужно.
    return VideoPage([
      for (final video in page.videos) video.channel.isEmpty ? video.named(video.title, channel.title) : video,
    ], next: page.next);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_channel?.title ?? widget.title)),
    body: FeedView(
      load: _load,
      header: _channel == null ? null : _Header(channel: _channel!),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.channel});

  final Channel channel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
    child: Row(
      spacing: 16,
      children: [
        CircleAvatar(
          radius: 32,
          backgroundColor: Look.surface,
          foregroundImage: channel.picture == null ? null : NetworkImage('${channel.picture}'),
          onForegroundImageError: channel.picture == null ? null : (_, _) {},
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(channel.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              if (channel.about case final about?) Text(about, style: const TextStyle(color: Look.quiet)),
            ],
          ),
        ),
      ],
    ),
  );
}
