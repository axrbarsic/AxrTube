/// Часть сказанного одним человеком. [who] — его номер, `null` — ещё неизвестно.
class RemarkPart {
  RemarkPart(this.who, this.from, this.to, String text) : text = _neat(text);

  final int? who;

  /// Миллисекунды от начала разговора.
  final int from, to;
  final String text;
  String? translated;

  static String _neat(String text) {
    final plain = text.trim();
    return plain.isEmpty ? plain : plain[0].toUpperCase() + plain.substring(1);
  }

  Map<String, Object?> get json => {'who': who, 'from': from, 'to': to, 'text': text, 'translated': translated};

  static RemarkPart of(Map<String, Object?> json) =>
      RemarkPart(json['who'] as int?, json['from'] as int? ?? 0, json['to'] as int? ?? 0, json['text']! as String)
        ..translated = json['translated'] as String?;
}

/// Сказанное за один раз. Кто что сказал, уточняется ещё несколько секунд, тогда части меняются целиком.
class Remark {
  Remark(this.id, this.language, this.target, this.parts);

  final int id;
  final String language, target;
  List<RemarkPart> parts;

  /// Имя файла с живым голосом, если его сохраняли.
  String? record;

  /// Перевод уже читали вслух.
  bool isSpoken = false;

  /// Сколько раз перевести не вышло.
  int failures = 0;
  final heardAt = DateTime.now();

  /// Переводить нечего: сказано на том же языке.
  bool get isNative => language == target;
  bool get isTranslated => isNative || parts.every((part) => part.translated != null);
  bool get knowsPeople => parts.every((part) => part.who != null);
  String get original => parts.map((part) => part.text).join(' ');
  String get translation => isNative ? original : parts.map((part) => part.translated ?? '').join(' ').trim();

  /// Новые части того же сказанного. Перевод уцелевших частей остаётся.
  void split(List<RemarkPart> next) {
    final known = {for (final part in parts) part.text: part.translated};
    for (final part in next) {
      part.translated ??= known[part.text];
    }
    parts = next;
  }

  Map<String, Object?> get json => {
    'language': language,
    'target': target,
    'record': record,
    'parts': [for (final part in parts) part.json],
  };

  static Remark of(int id, Map<String, Object?> json) => Remark(
    id,
    json['language']! as String,
    json['target']! as String,
    [for (final part in json['parts']! as List) RemarkPart.of((part as Map).cast())],
  )..record = json['record'] as String?;
}

/// Ещё не законченная фраза: слова могут поменяться.
typedef Draft = ({String language, int? who, String text});

/// Собирает разговор из строк телефона.
class TalkLog {
  TalkLog(this._targetOf);

  /// На какой язык переводить сказанное на этом.
  final String Function(String language) _targetOf;
  final remarks = <Remark>[];
  final heights = <int, int>{};
  Draft? draft;

  /// Фраза сейчас продолжается.
  bool isGoing = false;

  /// Возвращает сказанное, которое появилось или поменялось.
  Set<Remark> read(String lines) {
    final fresh = <Remark>{}, parts = <RemarkPart>[];
    (int, String)? open;
    void finish() {
      if (open case (final id, final language) when parts.isNotEmpty) {
        final known = remarks.where((one) => one.id == id).firstOrNull;
        final remark = known ?? Remark(id, language, _targetOf(language), []);
        remark.split([...parts]);
        if (known == null) remarks.add(remark);
        fresh.add(remark);
      }
      parts.clear();
      open = null;
    }

    int? person(String text) => switch (int.tryParse(text)) {
      final who? when who >= 0 => who,
      _ => null,
    };
    for (final line in lines.split('\n')) {
      switch (line.split('\t')) {
        case ['said', final id, final language]:
          finish();
          open = (int.parse(id), language);
        case ['part', final who, final from, final to, final text]:
          if (text.trim().isNotEmpty) parts.add(RemarkPart(person(who), int.parse(from), int.parse(to), text));
        case ['draft', final language, final who, final text]:
          draft = text.trim().isEmpty ? null : (language: language, who: person(who), text: text);
          if (draft != null) isGoing = true;
        case ['end']:
          draft = null;
          isGoing = false;
        case ['voice', final who, final height]:
          heights[int.parse(who)] = int.parse(height);
      }
    }
    finish();
    return fresh;
  }
}
