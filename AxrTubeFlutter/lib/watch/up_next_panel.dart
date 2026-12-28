import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';

import '../app/services.dart';
import '../feed/video.dart';
import '../feed/video_card.dart';
import '../look/look.dart';
import 'comments_sheet.dart';

/// «Далее»: автовоспроизведение, своя очередь и рекомендации. Касание включает ролик сразу.
class UpNextPanel extends StatelessWidget {
  const UpNextPanel({this.onClose, super.key});

  /// `null` — панель стоит рядом с роликом постоянно.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), playback = services.playback, look = Look.of(context);
    return Material(
      color: look.background,
      child: ListenableBuilder(
        listenable: Listenable.merge([playback, services.settings]),
        builder: (context, _) {
          final queue = playback.queue.videos, related = playback.page?.related ?? const <Video>[];
          Widget card(Video video, VoidCallback play) => VideoCard(
            key: ValueKey(video.id),
            video: video,
            isRow: true,
            onSelect: () {
              onClose?.call();
              play();
            },
          );
          return Column(
            children: [
              PanelHeader(
                title: 'Далее',
                onClose: onClose,
                extra: CupertinoSwitch(
                  value: services.settings.autoplay,
                  activeTrackColor: Look.brandRed,
                  onChanged: (isOn) => services.settings.autoplay = isOn,
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    if (queue.isNotEmpty) ...[
                      _section(look, 'Очередь'),
                      for (final (place, video) in queue.indexed)
                        Opacity(
                          opacity: video.id == playback.current?.id ? 0.5 : 1,
                          child: card(video, () => unawaited(playback.playQueue(place))),
                        ),
                      _section(look, 'Рекомендации'),
                    ],
                    for (final video in related) card(video, () => unawaited(playback.open(video))),
                    if (queue.isEmpty && related.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          'Рекомендации пока не загрузились',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14, color: look.secondary),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _section(Look look, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
    child: Text(
      title,
      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: look.secondary),
    ),
  );
}
