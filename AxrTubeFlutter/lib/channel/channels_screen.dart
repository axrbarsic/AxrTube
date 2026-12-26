import 'dart:async';

import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../feed/feed_view.dart';
import '../home/chrome.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import 'channel.dart';

/// Все подписки списком, закреплённые сверху. Гость видит каналы этого устройства.
class ChannelsScreen extends StatefulWidget {
  const ChannelsScreen({super.key});

  @override
  State<ChannelsScreen> createState() => _ChannelsScreenState();
}

class _ChannelsScreenState extends State<ChannelsScreen> {
  late final _followed = Scope.of(context).followed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_followed.isLoaded) unawaited(_followed.open());
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), isSignedIn = Scope.of(context).account.isSignedIn;
    return SubPage(
      title: 'Все подписки',
      builder: (context, insets) => RefreshIndicator(
        onRefresh: _followed.refresh,
        child: ListenableBuilder(
          listenable: _followed,
          builder: (context, _) {
            final channels = _followed.channels;
            return ListView(
              padding: EdgeInsets.fromLTRB(16, 0, 16, insets.bottom),
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('Подписки', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                ),
                Text(
                  '${isSignedIn ? 'Каналы YouTube' : 'Каналы на этом устройстве'}. Закреплённые остаются наверху.',
                  style: TextStyle(fontSize: 13, color: look.secondary),
                ),
                const SizedBox(height: 16),
                if (_followed.isLoading) const Spinner(),
                if (_followed.problem != null) ...[
                  Text(
                    'Не удалось обновить список каналов. Сохранённые закрепления доступны ниже.',
                    style: TextStyle(fontSize: 17, color: look.secondary),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(onPressed: _followed.refresh, child: const Text('Повторить')),
                  ),
                ],
                if (channels.isEmpty && _followed.isLoaded && !_followed.isLoading)
                  const SizedBox(
                    height: 120,
                    child: Center(
                      child: Text(
                        'Здесь пока нет каналов',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ..._section('Закреплённые', [...channels.where((channel) => _followed.isPinned(channel.id))]),
                ..._section('Все каналы', [...channels.where((channel) => !_followed.isPinned(channel.id))]),
              ],
            );
          },
        ),
      ),
    );
  }

  List<Widget> _section(String title, List<Channel> channels) => [
    if (channels.isNotEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      ),
    for (final channel in channels) _row(channel),
  ];

  Widget _row(Channel channel) {
    final look = Look.of(context), isPinned = _followed.isPinned(channel.id);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: look.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Press(
              squeezes: false,
              onTap: () => openChannel(context, channel.id, channel.title),
              child: Container(
                constraints: const BoxConstraints(minHeight: 60),
                alignment: Alignment.centerLeft,
                child: Text(channel.title.isEmpty ? 'Канал' : channel.title, style: const TextStyle(fontSize: 17)),
              ),
            ),
          ),
          IconPress(
            isPinned ? Icons.star : Icons.star_outline,
            label: '${isPinned ? 'Открепить' : 'Закрепить'}: ${channel.title}',
            size: 27,
            side: 48,
            color: isPinned ? const Color(0xFFFFCC00) : look.primary,
            touch: Touch.choice,
            onTap: () => _followed.togglePin(channel),
          ),
        ],
      ),
    );
  }
}
