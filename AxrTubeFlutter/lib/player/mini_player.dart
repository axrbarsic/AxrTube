import 'dart:async';

import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../feed/marks.dart';
import '../feed/video.dart';
import '../feed/wording.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../look/native_view.dart';
import '../look/touch.dart';
import 'playback.dart';
import 'player.dart';

/// Свёрнутый ролик над вкладками. Касание или движение вверх открывает его, вниз — закрывает.
class MiniPlayer extends StatefulWidget {
  const MiniPlayer({super.key});

  static const height = 68.0;

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer> {
  late final Playback _playback = Scope.of(context).playback;
  double _pull = 0;

  void _open() => openPlayer(context);
  void _close() => unawaited(_playback.close());

  @override
  Widget build(BuildContext context) {
    final down = _pull.clamp(0.0, 200.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (drag) => setState(() => _pull += drag.delta.dy),
      onVerticalDragEnd: (_) {
        final pull = _pull;
        setState(() => _pull = 0);
        if (pull < -40) _open();
        if (pull > 50) _close();
      },
      onVerticalDragCancel: () => setState(() => _pull = 0),
      child: Transform.translate(
        offset: Offset(0, down),
        child: Opacity(
          opacity: 1 - (down / 120).clamp(0, 0.7),
          child: SizedBox(
            height: MiniPlayer.height,
            child: ColoredBox(
              color: Look.of(context).elevated.withValues(alpha: 0.35),
              child: ListenableBuilder(
                listenable: _playback,
                builder: (context, _) => switch (_playback.current) {
                  final video? => ValueListenableBuilder(
                    valueListenable: _playback.state,
                    builder: (context, state, _) => _content(video, state),
                  ),
                  _ => const SizedBox.shrink(),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(Video video, PlayerState state) {
    final look = Look.of(context), isCombat = _playback.settings.combatMode;
    final all = _playback.length.inMilliseconds, now = NowPlaying.of(video, _playback);
    double part(Duration time) => all == 0 ? 0 : (time.inMilliseconds / all).clamp(0, 1).toDouble();
    final isSaved = Scope.of(context).library[video.id] != null;
    return Column(
      children: [
        SizedBox(
          height: 8,
          child: ColoredBox(
            color: look.track,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _bar(isSaved ? 1 : part(state.buffered), Look.cached),
                _bar(part(state.position), Look.played),
              ],
            ),
          ),
        ),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: Press(
                  squeezes: false,
                  onTap: _open,
                  child: Row(
                    spacing: 10,
                    children: [
                      if (isCombat)
                        Padding(
                          padding: const EdgeInsets.only(left: 10),
                          child: Icon(Icons.offline_bolt, size: 24, color: look.accent),
                        )
                      else
                        SizedBox(width: 107, height: 60, child: _picture(video, state)),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Row(
                              spacing: 6,
                              children: [
                                if (!isCombat && now != null) PlayingBars(state: now, color: look.accent, height: 14),
                                Expanded(
                                  child: Text(
                                    video.title.isEmpty ? 'Открываю…' : video.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: isCombat ? FontWeight.w500 : FontWeight.bold,
                                      color: isCombat ? look.primary : look.accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              _playback.problem ?? video.channel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: look.secondary),
                            ),
                          ],
                        ),
                      ),
                      if (isCombat && all > 0)
                        Text(
                          '−${Wording.clock(_playback.left)}',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: look.accent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Opacity(
                opacity: _playback.isOpening && !_playback.isRepairing ? 0.35 : 1,
                child: IconPress(
                  state.isEnded ? Icons.replay : (state.isPlaying ? Icons.pause : Icons.play_arrow),
                  label: state.isEnded ? 'Повторить' : (state.isPlaying ? 'Пауза' : 'Воспроизвести'),
                  size: 26,
                  side: 48,
                  color: look.primary,
                  touch: Touch.act,
                  onTap: _playback.isOpening && !_playback.isRepairing ? null : _playback.toggle,
                ),
              ),
              IconPress(
                Icons.close,
                label: 'Закрыть',
                size: 23,
                side: 48,
                color: look.primary,
                touch: Touch.act,
                onTap: _close,
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bar(double part, Color color) => FractionallySizedBox(
    alignment: Alignment.centerLeft,
    widthFactor: part,
    child: ColoredBox(color: color),
  );

  Widget _picture(Video video, PlayerState state) {
    if (_playback.withPicture && state.picture != null) {
      return ColoredBox(
        color: Colors.black,
        child: Center(
          child: AspectRatio(aspectRatio: state.picture!.aspect, child: NativeView.video(state.picture!.texture)),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: Look.of(context).placeholder, child: Picture(video.covers, isCover: true)),
        if (_playback.isSoundOnly)
          Align(
            alignment: Alignment.bottomLeft,
            child: Container(
              margin: const EdgeInsets.all(3),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(3)),
              child: const Icon(Icons.headphones, size: 11, color: Colors.white),
            ),
          ),
      ],
    );
  }
}
