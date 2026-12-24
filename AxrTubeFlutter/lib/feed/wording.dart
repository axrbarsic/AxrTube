/// Смысл коротких надписей YouTube: числа, длительность, давность.
abstract final class Wording {
  static const _scales = {'k': 1e3, 'm': 1e6, 'b': 1e9, 'тыс': 1e3, 'млн': 1e6, 'млрд': 1e9};
  static final _number = RegExp(
    r'(\d{1,3}(?:[\s,.\u00A0\u202F]\d{3})+(?!\d)|\d+(?:[.,]\d+)?)[\s\u00A0\u202F]*(тыс|млн|млрд|[KkMmBb]\b)?',
  );
  static final _notDigit = RegExp(r'\D');

  /// Первое число надписи: «1,234 views», «1.5K», «829 тыс.», «1 234 567 просмотров».
  static int? number(String text) {
    final match = _number.firstMatch(text);
    if (match == null) return null;
    final digits = match.group(1)!, whole = int.parse(digits.replaceAll(_notDigit, ''));
    final scale = _scales[match.group(2)?.toLowerCase()];
    if (scale == null) return whole;
    return ((double.tryParse(digits.replaceAll(',', '.')) ?? whole.toDouble()) * scale).round();
  }

  static bool isViewCount(String text) => _mentions(text, const ['view', 'watching', 'просмотр', 'зрител']);

  /// «12:34» или «1:02:03».
  static Duration? duration(String text) {
    final units = text.split(':').map((part) => int.tryParse(part.trim())).toList();
    if (units.length < 2 || units.length > 3 || units.contains(null)) return null;
    return Duration(seconds: units.fold(0, (sum, unit) => sum * 60 + unit!));
  }

  /// Говорит ли надпись о дате выхода. Саму надпись показываем как есть.
  static bool isAge(String text) => _mentions(text, const [
    'today', 'yesterday', ' ago', 'streamed ', 'premiered ', 'started ', //
    'сегодня', 'вчера', ' назад', 'трансляция ', 'премьера ', 'началось ',
  ]);

  static final _age = RegExp(r'(\d+)\s*([a-zа-я]+)', caseSensitive: false);

  /// Возраст ролика, если он не больше недели: «5h ago», «2 дня назад», «вчера».
  static Duration? age(String text) {
    final low = text.toLowerCase();
    if (!isAge(low)) return null;
    if (low.contains('yesterday') || low.contains('вчера')) return const Duration(days: 1);
    if (low.contains('today') || low.contains('сегодня')) return Duration.zero;
    final match = _age.firstMatch(low);
    if (match == null) return null;
    final count = int.parse(match[1]!), unit = match[2]!;
    bool starts(List<String> marks) => marks.any(unit.startsWith);
    // «mo» и «мес» — месяцы, хотя начинаются как минуты.
    if (starts(const ['mo', 'мес'])) return null;
    final age = switch (unit) {
      _ when starts(const ['s', 'сек']) => Duration(seconds: count),
      _ when starts(const ['m', 'мин']) => Duration(minutes: count),
      _ when starts(const ['h', 'ч']) => Duration(hours: count),
      _ when starts(const ['d', 'д']) => Duration(days: count),
      _ => null,
    };
    return age == null || age > const Duration(days: 7) ? null : age;
  }

  static bool isPremiere(String text) => text.startsWith('Scheduled for ');

  static bool _mentions(String text, List<String> marks) => marks.any(text.toLowerCase().contains);

  /// «1,2 млн просм.»: полное слово вытеснило бы из карточки дату.
  static String views(int count) {
    String short(double value) =>
        value.toStringAsFixed(value < 10 ? 1 : 0).replaceFirst('.0', '').replaceFirst('.', ',');
    final number = switch (count) {
      >= 1000000000 => '${short(count / 1e9)} млрд',
      >= 1000000 => '${short(count / 1e6)} млн',
      >= 1000 => '${short(count / 1e3)} тыс.',
      _ => '$count',
    };
    return '$number просм.';
  }

  /// «3:07» или «1:02:03».
  static String clock(Duration time) {
    String two(int value) => '$value'.padLeft(2, '0');
    final minutes = time.inMinutes % 60, seconds = two(time.inSeconds % 60);
    return time.inHours > 0 ? '${time.inHours}:${two(minutes)}:$seconds' : '$minutes:$seconds';
  }
}
