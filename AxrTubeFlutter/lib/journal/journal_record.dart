import 'dart:convert';

/// `mark` — человек сам отметил, что здесь что-то не так.
enum JournalLevel { notice, error, mark }

/// Одна строка журнала.
class JournalRecord {
  const JournalRecord({required this.at, required this.level, required this.area, required this.text, this.times});

  final DateTime at;
  final JournalLevel level;
  final String area, text;

  /// Сколько раз это повторилось подряд.
  final int? times;

  bool repeats(JournalRecord other) => level == other.level && area == other.area && text == other.text;

  String get line => jsonEncode({
    'area': area,
    'at': at.toUtc().toIso8601String(),
    'level': level.name,
    'text': text,
    'times': ?times,
  });

  /// Недописанная при сбое строка пропускается, остальные читаются.
  static List<JournalRecord> readAll(String text) => [
    for (final line in const LineSplitter().convert(text)) ?_read(line),
  ];

  static JournalRecord? _read(String line) {
    try {
      final map = jsonDecode(line) as Map<String, Object?>;
      return JournalRecord(
        at: DateTime.parse(map['at']! as String),
        level: JournalLevel.values.byName(map['level']! as String),
        area: map['area']! as String,
        text: map['text']! as String,
        times: map['times'] as int?,
      );
    } on Object {
      return null;
    }
  }
}

/// Убирает из журнала то, чему там не место: ключи, адреса с подписью, почту.
abstract final class JournalScrubber {
  static const limit = 1500;

  static final _rules = <(RegExp, String Function(Match))>[
    // Подпись потока лежит и в пути, и в параметрах, поэтому от адреса остаётся только сервер.
    (RegExp(r'''(https?://[^/\s"'?)]+)[^\s"')]*'''), (found) => '${found[1]}/…'),
    (RegExp(r'[\w.+-]+@[\w-]+(\.[\w-]+)+'), (_) => '<почта>'),
    (RegExp(r'ya29\.[\w.-]+'), (_) => '<ключ>'),
    (
      RegExp(
        r'''\b(bearer|oauth|sapisidhash|(?:access_|refresh_|id_)?token|api_?key|cookie|password|secret)\b(["'=:\s]+)[\w.\-/+%]{8,}''',
        caseSensitive: false,
      ),
      (found) => '${found[1]}${found[2]}<ключ>',
    ),
  ];

  static String clean(String text) {
    final short = text.length > limit ? text.substring(0, limit) : text;
    return _rules.fold(short, (text, rule) => text.replaceAllMapped(rule.$1, rule.$2));
  }
}
