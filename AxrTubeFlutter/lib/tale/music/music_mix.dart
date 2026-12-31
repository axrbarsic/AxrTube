import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'mood.dart';
import 'music_loop.dart';

/// Подкладывает музыку под голос: пока говорят, она тише, в паузах поднимается.
abstract final class MusicMix {
  /// Громкость под речью и в паузах, доли от громкости куска.
  static const _under = 0.30, _open = 0.75;
  static const _longest = Duration(seconds: 2);
  static const _cross = 3.0, _start = 1.0, _farewell = 2.5;

  /// [sound] — моно, 16 бит, без заголовка; [out] появляется только целиком.
  static void lay(File sound, File out, int rate, List<MoodTurn> turns, {int seed = 0}) {
    final loops = {for (final turn in turns) turn.mood: MusicLoop.make(turn.mood, seed: seed)};
    final from = sound.openSync(), draft = File('${out.path}.new'), to = draft.openSync(mode: FileMode.write);
    final whole = sound.lengthSync() ~/ 2, shares = {for (final mood in loops.keys) mood: 0.0};
    final calm = 1 / (_cross * rate), ratio = MusicLoop.rate / rate;
    final rise = 1 - exp(-1 / (0.05 * rate)), fall = 1 - exp(-1 / (0.6 * rate));
    shares[turns.first.mood] = 1;
    var place = 0, turn = 0, loud = 0.0;
    final watch = Stopwatch()..start();
    try {
      while (place < whole) {
        final bytes = from.readSync(1 << 17), voice = Int16List.sublistView(bytes, 0, bytes.length ~/ 2 * 2);
        if (voice.isEmpty) break;
        for (var at = 0; at < voice.length; at++, place++) {
          while (turn + 1 < turns.length && turns[turn + 1].at * rate <= place * 1000) {
            turn++;
          }
          final spoken = voice[at] / 32768, level = spoken.abs();
          loud += (level - loud) * (level > loud ? rise : fall);
          final time = place * ratio;
          var music = 0.0;
          for (final MapEntry(key: mood, value: loop) in loops.entries) {
            final goal = mood == turns[turn].mood ? 1.0 : 0.0, now = shares[mood]!;
            if (now != goal) shares[mood] = goal > now ? min(1, now + calm) : max(0, now - calm);
            if (now == 0) continue;
            final here = time.floor(), next = loop[(here + 1) % loop.length], value = loop[here % loop.length];
            music += (value + (next - value) * (time - here)) * sin(now * pi / 2);
          }
          final hush = min(1, loud / 0.05),
              edge = min(1, min(place / (_start * rate), (whole - place) / (_farewell * rate)));
          final sum = spoken * 0.92 + music * (_open + (_under - _open) * hush) * edge;
          voice[at] = (sum.clamp(-1, 1) * 32767).round();
        }
        to.writeFromSync(bytes, 0, voice.lengthInBytes);
        // Без передышек свёрнутое приложение iPhone закрыл бы за долгую работу процессора.
        // Дольше двух секунд кусок не сводится: значит, приложение было заморожено.
        sleep(watch.elapsed < _longest ? watch.elapsed : _longest);
        watch.reset();
      }
    } finally {
      from.closeSync();
      to.closeSync();
    }
    draft.renameSync(out.path);
  }
}
