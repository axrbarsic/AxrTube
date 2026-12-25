import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../feed/news.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import 'channel.dart';
import 'channels_screen.dart';
import 'followed.dart';

/// Кружки каналов над подписками. У кого есть новое, тот обведён кольцом и стоит первым.
class ChannelStrip extends StatelessWidget {
  const ChannelStrip({required this.followed, required this.news, super.key});

  final Followed followed;
  final SubscriptionNews news;

  /// Порядок держится на разделе «Новое», а не на открытых роликах: под пальцем ряд не прыгает.
  List<Channel> get _ordered {
    final all = followed.channels;
    bool isFirst(Channel channel) =>
        news.items.any((item) => item.channelId == null ? item.channel == channel.title : item.channelId == channel.id);
    return [...all.where(isFirst), ...all.where((channel) => !isFirst(channel))];
  }

  @override
  Widget build(BuildContext context) {
    final channels = _ordered, look = Look.of(context);
    if (channels.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 86,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(left: 12, top: 4),
                itemCount: channels.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, index) =>
                    _Item(channel: channels[index], hasNews: news.hasNews(channels[index].id, channels[index].title)),
              ),
            ),
          ),
          Press(
            onTap: () => Scope.of(context).pages.open(const ChannelsScreen()),
            squeezes: false,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'Все',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: look.accent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({required this.channel, required this.hasNews});

  final Channel channel;
  final bool hasNews;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), avatars = Scope.of(context).avatars;
    if (channel.picture == null) avatars.ask(channel.id);
    return Press(
      onTap: () => openChannel(context, channel.id, channel.title),
      child: SizedBox(
        width: 64,
        child: Column(
          spacing: 6,
          children: [
            Container(
              foregroundDecoration: hasNews ? _Ring(look.accent) : null,
              child: ListenableBuilder(
                listenable: avatars,
                builder: (_, _) => Avatar(title: channel.title, size: 56, link: channel.picture ?? avatars[channel.id]),
              ),
            ),
            Text(
              channel.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: look.secondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Кольцо чуть снаружи аватара.
class _Ring extends Decoration {
  const _Ring(this.color);

  final Color color;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _RingPainter(color);
}

class _RingPainter extends BoxPainter {
  _RingPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size!;
    canvas.drawCircle(
      size.center(offset),
      size.width / 2 + 2.75,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }
}
