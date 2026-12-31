import 'dart:math';
import 'dart:typed_data';

import 'mood.dart';

/// Из чего сложена музыка настроения. Ноты — номера MIDI, всё в одной тональности: настроения переходят друг в друга
/// без фальши.
class _Score {
  const _Score(
    this.chords,
    this.hold, {
    required this.tones,
    required this.notes,
    required this.beat,
    this.gleam = 0.5,
    this.pulse = 0,
    this.stride = 0,
    this.swell = 0,
  });

  final List<List<int>> chords;

  /// Сколько секунд держится аккорд.
  final double hold;

  /// Призвуки подложки: чем их больше, тем она светлее.
  final List<double> tones;

  /// Из чего складывается мелодия и сколько долей в аккорде.
  final List<int> notes;
  final int beat;

  /// Как часто звучит нота мелодии, от 0 до 1.
  final double gleam;

  /// Глухие удары в аккорде и их сила.
  final int stride;
  final double pulse;

  /// Насколько подложка дышит.
  final double swell;
}

/// Кусок музыки, который повторяется без шва. Всё сочиняется здесь: чужих записей нет.
abstract final class MusicLoop {
  static const rate = 22050;

  static const _scores = {
    Mood.calm: _Score(
      [
        [48, 55, 64, 71],
        [45, 52, 60, 67],
        [41, 48, 57, 64],
        [43, 50, 59, 64],
      ],
      8,
      tones: [1, 0.35, 0.12],
      notes: [72, 74, 76, 79, 81],
      beat: 4,
      gleam: 0.45,
    ),
    Mood.bright: _Score(
      [
        [48, 55, 64, 67],
        [43, 50, 59, 67],
        [45, 52, 60, 69],
        [41, 48, 57, 65],
      ],
      5,
      tones: [1, 0.5, 0.25, 0.12],
      notes: [72, 76, 79, 84, 81, 79, 76, 74],
      beat: 8,
      gleam: 0.8,
    ),
    Mood.sad: _Score(
      [
        [45, 52, 60, 64],
        [41, 48, 57, 64],
        [48, 55, 60, 64],
        [40, 47, 55, 64],
        [45, 52, 60, 64],
        [38, 50, 57, 65],
        [41, 48, 57, 60],
        [40, 47, 56, 64],
      ],
      7,
      tones: [1, 0.28, 0.08],
      notes: [76, 74, 72, 71, 69, 64],
      beat: 4,
      gleam: 0.5,
    ),
    Mood.tense: _Score(
      [
        [33, 45, 52, 53],
        [33, 45, 51, 52],
        [32, 44, 51, 56],
        [33, 45, 52, 58],
      ],
      8,
      tones: [1, 0.6, 0.4, 0.25, 0.15],
      notes: [77, 76, 82],
      beat: 4,
      gleam: 0.15,
      pulse: 0.9,
      stride: 8,
      swell: 0.5,
    ),
    Mood.solemn: _Score(
      [
        [33, 45, 57, 64, 69],
        [41, 48, 57, 65, 69],
        [36, 48, 55, 64, 72],
        [43, 50, 59, 67, 71],
      ],
      7,
      tones: [1, 0.55, 0.35, 0.2, 0.1],
      notes: [69, 72, 76, 79],
      beat: 4,
      gleam: 0.2,
      pulse: 0.8,
      stride: 2,
      swell: 0.25,
    ),
  };

  /// Громкость у всех одинакова: среднее отклонение 0,1. [seed] меняет мелодию, а характер остаётся.
  static Float32List make(Mood mood, {int seed = 0}) {
    final score = _scores[mood]!, luck = Random(seed * 31 + mood.index);
    final hold = (score.hold * rate).round(), rounds = (50 / (score.hold * score.chords.length)).ceil();
    final count = score.chords.length * rounds, sound = Float32List(hold * count);
    final wave = _wave(score.tones), bell = _wave(const [1, 0, 0.18, 0.05]);
    for (var place = 0; place < count; place++) {
      final start = place * hold, chord = score.chords[place % score.chords.length];
      for (final (index, note) in chord.indexed) {
        final power = index == 0 ? 0.30 : 0.16;
        for (final off in const [-0.07, 0.0, 0.06]) {
          _pad(sound, wave, start, hold, note + off, power, score.swell, luck.nextDouble());
        }
      }
      for (var beat = 0; beat < score.beat; beat++) {
        if (luck.nextDouble() > score.gleam) continue;
        final note = score.notes[(score.beat > 4 ? beat + luck.nextInt(2) : luck.nextInt(99)) % score.notes.length];
        final at = start + (beat * hold / score.beat + luck.nextDouble() * 0.02 * rate).round();
        _bell(sound, bell, at, note, 0.10 + 0.08 * luck.nextDouble(), score.beat > 4 ? 0.7 : 1.6);
      }
      for (var beat = 0; beat < score.stride; beat++) {
        // Сердце бьётся парами: сильный удар и слабый.
        final isWeak = score.stride > 4 && beat.isOdd, shift = isWeak ? -0.55 : 0.0;
        _drum(sound, start + ((beat + shift) * hold / score.stride).round(), score.pulse * (isWeak ? 0.5 : 1));
      }
    }
    return _level(_room(sound));
  }

  static double _pitch(double note) => 440 * pow(2, (note - 69) / 12).toDouble();

  static Float32List _wave(List<double> tones) {
    final wave = Float32List(2049);
    for (var at = 0; at <= 2048; at++) {
      for (final (index, power) in tones.indexed) {
        wave[at] += power * sin(2 * pi * at * (index + 1) / 2048);
      }
    }
    return wave;
  }

  /// Нота подложки: плавно вырастает и уходит уже под следующий аккорд. За концом куска продолжается с начала.
  static void _pad(
    Float32List sound,
    Float32List wave,
    int start,
    int hold,
    double note,
    double power,
    double swell,
    double phase,
  ) {
    final rise = rate * 2, whole = hold + rise, step = _pitch(note) * 2048 / rate;
    var turn = phase * 2048;
    for (var at = 0; at < whole; at++) {
      final edge = min(1, min(at, whole - at) / rise);
      final breath = 1 - swell * (0.5 + 0.5 * cos(2 * pi * at / hold));
      sound[(start + at) % sound.length] += wave[turn.toInt()] * power * edge * edge * (3 - 2 * edge) * breath;
      turn += step;
      if (turn >= 2048) turn -= 2048;
    }
  }

  static void _bell(Float32List sound, Float32List wave, int start, int note, double power, double length) {
    final step = _pitch(note.toDouble()) * 2048 / rate, fall = exp(-1 / (length * rate)), soft = rate ~/ 60;
    var turn = 0.0, now = power;
    for (var at = 0; now > 0.0005; at++) {
      sound[(start + at) % sound.length] += wave[turn.toInt()] * now * min(1, at / soft);
      now *= fall;
      turn += step;
      if (turn >= 2048) turn -= 2048;
    }
  }

  static void _drum(Float32List sound, int start, double power) {
    var turn = 0.0;
    for (var at = 0; at < rate ~/ 2; at++) {
      final time = at / rate;
      turn += 2 * pi * (42 + 45 * exp(-time * 28)) / rate;
      sound[(start + at) % sound.length] += sin(turn) * power * exp(-time * 9) * min(1, at / 60);
    }
  }

  /// Гулкое помещение. Проходим кусок дважды: хвост конца попадает в начало, и шва не слышно.
  static Float32List _room(Float32List dry) {
    final length = dry.length, wet = Float32List(length);
    for (final (delay, back) in const [(1237, 0.80), (1531, 0.78), (1811, 0.76), (2087, 0.74)]) {
      final line = Float32List(delay);
      var place = 0, dull = 0.0;
      for (var at = 0; at < length * 2; at++) {
        final echo = line[place];
        dull += (echo - dull) * 0.45;
        line[place] = dry[at % length] * 0.25 + dull * back;
        if (++place == delay) place = 0;
        if (at >= length) wet[at - length] += echo;
      }
    }
    for (var at = 0; at < length; at++) {
      wet[at] = dry[at] * 0.7 + wet[at] * 0.6;
    }
    return wet;
  }

  static Float32List _level(Float32List sound) {
    var sum = 0.0;
    for (final value in sound) {
      sum += value * value;
    }
    final scale = 0.1 / sqrt(sum / sound.length);
    for (var at = 0; at < sound.length; at++) {
      sound[at] *= scale;
    }
    return sound;
  }
}
