import 'package:flutter/material.dart';

import '../look/press.dart';
import '../look/touch.dart';
import 'playback.dart';
import 'touch.dart';

/// Перемотка на 10 секунд. Быстрые нажатия складываются.
class SkipButton extends StatelessWidget {
  const SkipButton({
    required this.playback,
    required this.isForward,
    required this.color,
    this.size = 38.4,
    this.onTap,
    super.key,
  });

  final Playback playback;
  final bool isForward;
  final Color color;
  final double size;

  /// Кроме самой перемотки.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isAvailable = !playback.isOpening && playback.length > Duration.zero;
    return Opacity(
      opacity: isAvailable ? 1 : 0.35,
      child: Press(
        label: isForward ? 'Вперёд на 10 секунд' : 'Назад на 10 секунд',
        touch: Touch.act,
        onTap: isAvailable
            ? () {
                playback.skip(Duration(seconds: isForward ? TapSeek.step : -TapSeek.step));
                onTap?.call();
              }
            : null,
        child: SizedBox.square(
          dimension: 52,
          child: Icon(isForward ? Icons.forward_10 : Icons.replay_10, size: size, color: color),
        ),
      ),
    );
  }
}

/// Значок главной кнопки: пауза, играть или сначала.
IconData playIcon({required bool isPlaying, required bool isEnded}) =>
    isEnded ? Icons.replay : (isPlaying ? Icons.pause : Icons.play_arrow);

String playLabel({required bool isPlaying, required bool isEnded}) =>
    isEnded ? 'Повторить' : (isPlaying ? 'Пауза' : 'Воспроизвести');
