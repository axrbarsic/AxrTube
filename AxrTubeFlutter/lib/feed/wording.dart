import '../core/json.dart';
import 'video.dart';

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

  /// Подпись о дате выхода в карточке незнакомого вида. Название ролика не смотрим: в нём «вчера» ничего не значит.
  static String? ageIn(Json card) {
    String? found;
    card.walk((name, value) {
      if (found != null || name == 'title' || name == 'headline') return true;
      if (name.endsWith('Text') || name == 'content' || name == 'text') {
        found = [value.string, value.text].nonNulls.where(isAge).firstOrNull;
      }
      return found != null;
    }, depth: 10);
    return found;
  }

  static final _age = RegExp(r'(\d+)\s*([a-zа-я]+)', caseSensitive: false);

  /// Начала слов: «mo» и «мес» проверяются раньше минут.
  static const _units = {
    'mo': Duration(days: 30), 'мес': Duration(days: 30), 's': Duration(seconds: 1), 'сек': Duration(seconds: 1), //
    'm': Duration(minutes: 1), 'мин': Duration(minutes: 1), 'h': Duration(hours: 1), 'ч': Duration(hours: 1),
    'd': Duration(days: 1), 'д': Duration(days: 1), 'w': Duration(days: 7), 'нед': Duration(days: 7),
    'y': Duration(days: 365), 'г': Duration(days: 365), 'л': Duration(days: 365),
  };

  /// Примерный возраст ролика: «5h ago», «2 дня назад», «вчера».
  static Duration? age(String text) {
    final low = text.toLowerCase();
    if (!isAge(low)) return null;
    if (low.contains('yesterday') || low.contains('вчера')) return const Duration(days: 1);
    if (low.contains('today') || low.contains('сегодня')) return Duration.zero;
    final match = _age.firstMatch(low);
    if (match == null) return null;
    final unit = _units.entries.where((unit) => match[2]!.startsWith(unit.key)).firstOrNull;
    return unit == null ? null : unit.value * int.parse(match[1]!);
  }

  static const _russian = {
    'second': ('секунду', 'секунды', 'секунд'),
    'minute': ('минуту', 'минуты', 'минут'),
    'hour': ('час', 'часа', 'часов'),
    'day': ('день', 'дня', 'дней'),
    'week': ('неделю', 'недели', 'недель'),
    'month': ('месяц', 'месяца', 'месяцев'),
    'year': ('год', 'года', 'лет'),
  };
  static final _english = RegExp(r'(\d+)\s+(second|minute|hour|day|week|month|year)s?\s+ago', caseSensitive: false);

  /// Телевизионная лента пишет давность по-английски, на карточке она по-русски.
  static String published(String text) {
    final match = _english.firstMatch(text);
    if (match == null) return text;
    final count = int.parse(match[1]!), forms = _russian[match[2]!.toLowerCase()]!;
    return '$count ${plural(count, forms.$1, forms.$2, forms.$3)} назад';
  }

  /// Давность словами, когда известна точная дата: «3 дня назад».
  static String ago(Duration passed) {
    final days = passed.inDays;
    final (count, unit) = switch (days) {
      >= 365 => (days ~/ 365, 'year'),
      >= 30 => (days ~/ 30, 'month'),
      >= 7 => (days ~/ 7, 'week'),
      >= 1 => (days, 'day'),
      _ when passed.inHours > 0 => (passed.inHours, 'hour'),
      _ => (passed.inMinutes.clamp(1, 59), 'minute'),
    };
    final (one, few, many) = _russian[unit]!;
    return '$count ${plural(count, one, few, many)} назад';
  }

  static String plural(int count, String one, String few, String many) {
    final tail = count % 10, tens = count % 100;
    if (tail == 1 && tens != 11) return one;
    return tail >= 2 && tail <= 4 && (tens < 12 || tens > 14) ? few : many;
  }

  static bool isPremiere(String text) => text.startsWith('Scheduled for ');

  static bool _mentions(String text, List<String> marks) => marks.any(text.toLowerCase().contains);

  /// «1,2 млн»: до десяти с одним знаком, как у YouTube, без округления вверх.
  static String compact(int count) {
    for (final (scale, name) in const [(1000000000, 'млрд'), (1000000, 'млн'), (1000, 'тыс.')]) {
      if (count < scale) continue;
      final tenths = count * 10 ~/ scale;
      return tenths < 100 && tenths % 10 != 0 ? '${tenths ~/ 10},${tenths % 10} $name' : '${tenths ~/ 10} $name';
    }
    return '$count';
  }

  static String views(int count) =>
      '${compact(count)} ${count >= 1000 ? 'просмотров' : plural(count, 'просмотр', 'просмотра', 'просмотров')}';

  /// «1,2 млн просмотров · 3 дня назад».
  static String details(Video video) => [
    if (video.views case final count?)
      video.isLive ? '${compact(count)} ${plural(count, 'зритель', 'зрителя', 'зрителей')}' : views(count),
    if (video.published case final text? when text.isNotEmpty && !video.isLive) published(text),
  ].join(' · ');

  static String bytes(int count) {
    if (count < 1000) return '$count байт';
    if (count < 1000000) return '${count ~/ 1000} КБ';
    final (value, unit) = count < 1000000000 ? (count / 1e6, 'МБ') : (count / 1e9, 'ГБ');
    final digits = count < 1000000000 ? 1 : 2;
    return '${value.toStringAsFixed(digits).replaceFirst(RegExp(r'\.?0+$'), '').replaceFirst('.', ',')} $unit';
  }

  /// Время дня: «13:05».
  static String hour(DateTime time) => '${time.hour}:${'${time.minute}'.padLeft(2, '0')}';

  /// «3:07» или «1:02:03».
  static String clock(Duration time) {
    String two(int value) => '$value'.padLeft(2, '0');
    final minutes = time.inMinutes % 60, seconds = two(time.inSeconds % 60);
    return time.inHours > 0 ? '${time.inHours}:${two(minutes)}:$seconds' : '$minutes:$seconds';
  }
}
