/// Голоса Supertonic 3 по номерам. Первые пять женские, остальные мужские.
abstract final class Voices {
  static const titles = {
    5: 'Мужской',
    6: 'Мужской, низкий',
    7: 'Мужской, спокойный',
    8: 'Мужской, бодрый',
    9: 'Мужской, бас',
    2: 'Женский',
    1: 'Женский, высокий',
    3: 'Женский, ровный',
    0: 'Женский, мягкий',
    4: 'Женский, низкий',
  };

  /// Замер каждого голоса, герцы.
  static const _heights = [195, 288, 204, 201, 175, 161, 119, 129, 132, 98];

  static bool isWoman(int voice) => voice < 5;

  /// Выше обычно говорят женщины и дети.
  static const border = 165;

  /// Свободный голос того же пола и похожей высоты. Заняты все — любой похожий.
  static int near(int? height, {required Iterable<int> taken, required int favourite}) {
    final isHigh = height == null ? isWoman(favourite) : height >= border;
    final fit = [
      for (var voice = 0; voice < 10; voice++)
        if (isWoman(voice) == isHigh) voice,
    ];
    // Выбранный человеком голос достаётся первому, кому он подходит.
    if (fit.contains(favourite) && !taken.contains(favourite)) return favourite;
    final free = fit.where((voice) => !taken.contains(voice)).toList(), from = free.isEmpty ? fit : free;
    final goal = height ?? _heights[favourite];
    return from.reduce((one, two) => (_heights[one] - goal).abs() <= (_heights[two] - goal).abs() ? one : two);
  }
}
