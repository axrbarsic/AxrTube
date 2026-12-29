import 'package:flutter/material.dart';

import '../player/stage_notes.dart';
import 'pulse_watch.dart';
import 'pulse_words.dart';

/// Колесо ожидания у фильма из раздачи: под ним видно, чего ждём и как быстро оно идёт.
class PulseNote extends StatelessWidget {
  const PulseNote(this.watch, {super.key});

  final PulseWatch watch;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: watch,
    builder: (context, _) {
      final pulse = watch.pulse, speed = watch.speed;
      final now = PulseWords.now(pulse, isWaiting: true, speed: speed, supply: watch.supply, problem: watch.problem);
      return LoadingNote(
        text: pulse == null || pulse.isWhole ? now : '$now\n${PulseWords.brief(pulse, speed)}',
        part: pulse?.wanted?.part,
      );
    },
  );
}
