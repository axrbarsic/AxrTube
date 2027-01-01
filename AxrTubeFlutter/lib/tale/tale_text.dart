import 'tale_roles.dart';

/// Предложение, которое голос прочтёт за один раз. [words] — то, что видно на экране, [role] — чьи это слова.
typedef TaleLine = ({String text, List<TaleWord> words, bool endsParagraph, String? role});

/// Слово на экране; [isJoined] — стоит вплотную к прошлому, как в японском.
typedef TaleWord = ({String text, bool isJoined});

/// Готовит чужой текст к чтению вслух: стенограмму, статью, письмо.
abstract final class TaleText {
  /// Длиннее голос сбивается с дыхания.
  static const longest = 180;

  static final _timing = RegExp(r'^\s*(\d+\s*$|(\d+:)?\d{1,2}:\d{2}([.,]\d+)?\s*(-->.*)?$)');
  static final _stamp = RegExp(r'^\s*[\[(]?(\d+:)?\d{1,2}:\d{2}([.,]\d+)?[\])]?\s+');
  static final _headline = RegExp(r'^\s*(#+|[-*•])\s+');
  static final _noise = RegExp(r'<[^<>\n]{1,80}>|https?://\S+|[*_`#>|]+(?=\S)|(?<=\S)[*_`|]+');
  static final _end = RegExp(r'(?<=[.!?…]["»”)]*)\s+|(?<=[。！？])');
  static final _soft = RegExp(r'(?<=[,;:—、，])\s*|\s+(?=[—–-]\s)');
  static final _japanese = RegExp('[\u3040-\u30ff\u4e00-\u9fff]');
  static final _chunk = RegExp(
    '[\u4e00-\u9fff々]+[\u3040-\u309f]*|[\u3040-\u309f]+|[\u30a0-\u30ffー]+|[^\u3040-\u30ff\u4e00-\u9fff々]+',
  );

  /// Роли, которые есть в тексте.
  static List<String> roles(String text) => TaleRoles.find([
    for (final line in text.split('\n'))
      line.replaceFirst(_stamp, '').replaceFirst(_headline, '').replaceAll(_noise, '').trim(),
  ]);

  /// Абзацы без разметки, ссылок и времени из субтитров. Реплика каждой из [roles] — отдельный абзац.
  static List<String> paragraphs(String text, {Iterable<String> roles = const []}) {
    final lines = text.replaceAll('\r', '').split('\n');
    final isTranscript = lines.where((line) => _timing.hasMatch(line) || _stamp.hasMatch(line)).length > 2;
    final result = <String>[];
    var gathered = <String>[];
    void finish() {
      if (gathered.isNotEmpty) result.add(gathered.join(' '));
      gathered = [];
    }

    for (final raw in lines) {
      if (isTranscript && (_timing.hasMatch(raw) || raw.startsWith('WEBVTT'))) continue;
      final line = (isTranscript ? raw.replaceFirst(_stamp, '') : raw)
          .replaceFirst(_headline, '')
          .replaceAll(_noise, ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      // «Источник:» без самой ссылки вслух не нужен.
      if (line.isEmpty || line.endsWith(':') && raw.contains('://')) {
        // Между репликами субтитров всегда пусто: это ещё не новый абзац.
        if (!isTranscript) finish();
        continue;
      }
      // Повтор соседней строки — примета автоматических субтитров.
      if (isTranscript && gathered.lastOrNull == line) continue;
      if (roles.contains(TaleRoles.nameIn(line))) finish();
      gathered.add(line);
      if (!isTranscript && line.length > 60 && RegExp(r'[.!?…。！？]["»”)]*$').hasMatch(line)) finish();
    }
    finish();
    return result.where((one) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(one)).toList();
  }

  static List<String> sentences(String paragraph) => [
    for (final one in paragraph.split(_end))
      if (one.trim() case final text when text.isNotEmpty) ...(text.length <= longest ? [text] : _cut(text)),
  ];

  /// Длинное предложение рвём по запятым, а если их нет — между словами.
  static List<String> _cut(String text) {
    final result = <String>[];
    var line = '';
    void add(String part, String glue) {
      if (line.isNotEmpty && line.length + part.length + 1 > longest) {
        result.add(line);
        line = '';
      }
      line = line.isEmpty ? part : '$line$glue$part';
    }

    final glue = _japanese.hasMatch(text) ? '' : ' ';
    for (final part in text.split(_soft).where((one) => one.trim().isNotEmpty)) {
      if (part.length <= longest) {
        add(part.trim(), glue);
      } else {
        for (final word in words(part)) {
          add(word.text, word.isJoined ? '' : ' ');
        }
      }
    }
    if (line.isNotEmpty) result.add(line);
    return result;
  }

  static List<TaleWord> words(String sentence) => [
    for (final word in sentence.split(RegExp(r'\s+')))
      if (word.isNotEmpty)
        for (final (index, part)
            in (_japanese.hasMatch(word) ? _chunk.allMatches(word).map((one) => one[0]!) : [word]).indexed)
          (text: part, isJoined: index > 0),
  ];

  /// Делит абзац на имя роли и её слова. Имени нет или оно не из [roles] — это рассказчик.
  static (String? role, String text) apart(String paragraph, Iterable<String> roles) {
    final name = TaleRoles.nameIn(paragraph);
    return roles.contains(name) ? (name, TaleRoles.withoutName(paragraph)) : (null, paragraph);
  }

  static List<TaleLine> lines(Iterable<String> paragraphs, {Iterable<String> roles = const []}) => [
    for (final paragraph in paragraphs)
      if (apart(paragraph, roles) case (final role, final body))
        if (sentences(body) case final all)
          for (final (index, text) in all.indexed)
            (text: text, words: words(text), endsParagraph: index == all.length - 1, role: role),
  ];
}
