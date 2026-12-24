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

  static bool isPremiere(String text) => text.startsWith('Scheduled for ');

  static bool _mentions(String text, List<String> marks) => marks.any(text.toLowerCase().contains);

  /// «1,2 млн просмотров».
  static String views(int count) {
    String short(double value) =>
        value.toStringAsFixed(value < 10 ? 1 : 0).replaceFirst('.0', '').replaceFirst('.', ',');
    if (count >= 1e9) return '${short(count / 1e9)} млрд просмотров';
    if (count >= 1e6) return '${short(count / 1e6)} млн просмотров';
    if (count >= 1e3) return '${short(count / 1e3)} тыс. просмотров';
    final tail = count % 100, last = count % 10;
    final word = tail ~/ 10 == 1 || last == 0 || last > 4 ? 'просмотров' : (last == 1 ? 'просмотр' : 'просмотра');
    return '$count $word';
  }

  /// «3:07» или «1:02:03».
  static String clock(Duration time) {
    String two(int value) => '$value'.padLeft(2, '0');
    final minutes = time.inMinutes % 60, seconds = two(time.inSeconds % 60);
    return time.inHours > 0 ? '${time.inHours}:${two(minutes)}:$seconds' : '$minutes:$seconds';
  }
}
