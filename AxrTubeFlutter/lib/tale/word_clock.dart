import 'dart:math';

import 'tale_text.dart';

/// Когда в озвученной фразе звучит каждое слово. Голос этого не говорит, но сам он известен до буквы, а паузы в звуке
/// видны: по длине слов и паузам на знаках время выходит с ошибкой около 0,07 с (сверено с распознаванием речи).
abstract final class WordClock {
  static final _vowel = RegExp('[аеёиоуыэюяіїєaeiouyáéíóúàèìòùâêîôûäëïöüãõåæøœαεηιουω]');

  /// Цифру читают словом: «1961» звучит как четыре слова.
  static final _digit = RegExp(r'\d');
  static final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final _stop = RegExp(r'[,.:;!?…—–、。！？]["»”)]*$');

  static double _weight(String word) => word
      .toLowerCase()
      .split('')
      .fold(
        0.6,
        (sum, letter) =>
            sum +
            (_vowel.hasMatch(letter)
                ? 1.5
                : _digit.hasMatch(letter)
                ? 6
                : _letter.hasMatch(letter)
                ? 1
                : 0),
      );

  /// Начала слов, миллисекунды от начала звука. [gaps] — тишина внутри фразы парами «начало, конец».
  static List<int> starts(List<TaleWord> words, int length, List<(int, int)> gaps) {
    if (words.isEmpty) return const [];
    final weights = [for (final word in words) _weight(word.text)];
    final spoken = length - gaps.fold(0, (sum, gap) => sum + gap.$2 - gap.$1);
    final pace = spoken / weights.reduce((a, b) => a + b);
    final passed = <double>[0];
    for (final weight in weights) {
      passed.add(passed.last + weight * pace);
    }
    // Каждая пауза встаёт на свой знак; по дороге лишние паузы и немые знаки пропускаются.
    final pieces = _match(words, passed, gaps), result = <int>[];
    for (var index = 0; index < pieces.length; index++) {
      final (first, from, _) = pieces[index];
      final isLast = index == pieces.length - 1;
      final next = isLast ? words.length : pieces[index + 1].$1, to = isLast ? length : pieces[index + 1].$3;
      final whole = passed[next] - passed[first];
      for (var word = first; word < next; word++) {
        result.add((from + (to - from) * (passed[word] - passed[first]) / whole).round());
      }
    }
    return result;
  }

  /// Куски между паузами: первое слово, когда оно звучит и когда перед ним замолчали.
  static List<(int, int, int)> _match(List<TaleWord> words, List<double> passed, List<(int, int)> gaps) {
    final stops = [
      for (var index = 0; index < words.length - 1; index++)
        if (_stop.hasMatch(words[index].text)) index + 1,
    ];
    final spoken = <double>[];
    var silence = 0;
    for (final (from, to) in gaps) {
      spoken.add((from - silence).toDouble());
      silence += to - from;
    }
    const muteStop = 400.0;
    double looseGap(int gap) => gaps[gap].$2 - gaps[gap].$1 < 150 ? 50 : 150;
    final cost = List.generate(stops.length + 1, (_) => List.filled(gaps.length + 1, 0.0));
    final step = List.generate(stops.length + 1, (_) => List.filled(gaps.length + 1, 0));
    for (var i = 0; i <= stops.length; i++) {
      for (var j = 0; j <= gaps.length; j++) {
        if (i == 0 && j == 0) continue;
        var best = double.infinity;
        void offer(double price, int kind) {
          if (price >= best) return;
          best = price;
          step[i][j] = kind;
        }

        if (i > 0 && j > 0) offer(cost[i - 1][j - 1] + (passed[stops[i - 1]] - spoken[j - 1]).abs(), 1);
        if (i > 0) offer(cost[i - 1][j] + muteStop, 2);
        if (j > 0) offer(cost[i][j - 1] + looseGap(j - 1), 3);
        cost[i][j] = best;
      }
    }
    final result = <(int, int, int)>[];
    for (var i = stops.length, j = gaps.length; i > 0 || j > 0;) {
      final kind = step[i][j];
      if (kind == 1) result.add((stops[i - 1], gaps[j - 1].$2, gaps[j - 1].$1));
      i = max(0, i - (kind == 3 ? 0 : 1));
      j = max(0, j - (kind == 2 ? 0 : 1));
    }
    return [(0, 0, 0), ...result.reversed];
  }
}
