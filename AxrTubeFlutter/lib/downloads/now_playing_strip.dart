import 'package:flutter/material.dart';

import '../app/services.dart';
import '../effects/beam_view.dart';
import '../feed/wording.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../player/playback.dart';
import '../player/player.dart';
import '../player/seek_bar.dart';

/// Полоска под играющей строкой: живой звук, пауза и перемотка, не выходя из списка.
class NowPlayingStrip extends StatelessWidget {
  const NowPlayingStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), playback = services.playback, look = Look.of(context);
    final small = TextStyle(fontSize: 11, color: look.secondary, fontFeatures: const [FontFeature.tabularFigures()]);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(12)),
      child: ListenableBuilder(
        listenable: Listenable.merge([playback.state, services.settings]),
        builder: (context, _) {
          final state = playback.state.value;
          return Row(
            spacing: 10,
            children: [
              Press(
                label: state.isEnded ? 'Повторить' : (state.isPlaying ? 'Пауза' : 'Воспроизвести'),
                touch: Touch.act,
                onTap: playback.toggle,
                child: CircleAvatar(
                  radius: 20,
                  backgroundColor: look.chipSelected,
                  child: Icon(
                    state.isEnded ? Icons.replay : (state.isPlaying ? Icons.pause : Icons.play_arrow),
                    size: 22,
                    color: look.chipSelectedText,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    SizedBox(height: 76, child: _sound(state, look, playback, isWave: services.settings.savedWave)),
                    SeekBar(playback: playback, isInline: true),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(Wording.clock(state.position), style: small),
                        Text(
                          playback.length > Duration.zero ? '-${Wording.clock(playback.left)}' : '--:--',
                          style: small,
                        ),
                      ],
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

  Widget _sound(PlayerState state, Look look, Playback playback, {required bool isWave}) => ExcludeSemantics(
    child: state.isPlaying
        ? BeamView(sound: playback.player.scope, isPlaying: true, parts: isWave ? BeamParts.wave : BeamParts.columns)
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 7,
            children: [
              Icon(Icons.graphic_eq, size: 14, color: look.secondary),
              Flexible(
                child: Text(
                  'Визуализация на паузе',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: look.secondary),
                ),
              ),
            ],
          ),
  );
}
