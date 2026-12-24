import 'package:flutter/material.dart';

import '../app/look.dart';
import '../app/open_video.dart';
import '../app/services.dart';

/// Свёрнутый плеер над вкладками.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final playback = Scope.of(context).playback;
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        final video = playback.current;
        if (video == null) return const SizedBox.shrink();
        return Material(
          color: Look.surface,
          child: InkWell(
            onTap: () => openPlayer(context),
            child: ValueListenableBuilder(
              valueListenable: playback.state,
              builder: (context, state, _) {
                final all = playback.length.inMilliseconds;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LinearProgressIndicator(
                      value: all == 0 ? 0 : (state.position.inMilliseconds / all).clamp(0, 1).toDouble(),
                      minHeight: 3,
                      color: Look.watched,
                      backgroundColor: const Color(0x33FFFFFF),
                    ),
                    Row(
                      children: [
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                video.title.isEmpty ? 'Открываю…' : video.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                playback.problem ?? video.channel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: Look.quiet),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: state.isPlaying ? 'Пауза' : 'Играть',
                          onPressed: playback.isOpening ? null : playback.player.toggle,
                          icon: Icon(state.isPlaying ? Icons.pause : Icons.play_arrow),
                        ),
                        IconButton(tooltip: 'Закрыть', onPressed: playback.close, icon: const Icon(Icons.close)),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}
