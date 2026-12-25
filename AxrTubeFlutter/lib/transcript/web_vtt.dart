/// Одна реплика субтитров.
class Cue {
  const Cue({required this.start, required this.end, required this.text, this.wordStarts, Duration? shownAt})
    : shownAt = shownAt ?? start;

  final Duration start, end;

  /// Когда показать: фраза появляется, только когда почти вся прозвучала.
  final Duration shownAt;
  final String text;

  /// Начало каждого слова; есть только у распознанной речи.
  final List<Duration>? wordStarts;
}

/// Последняя реплика, которая уже началась; -1 — ещё ни одна.
int cueAt(List<Cue> cues, Duration position) {
  var low = 0, high = cues.length;
  while (low < high) {
    final middle = (low + high) ~/ 2;
    cues[middle].shownAt <= position ? low = middle + 1 : high = middle;
  }
  return low - 1;
}

/// Разбор субтитров WebVTT, включая «бегущие» распознанные субтитры YouTube.
///
/// Распознанная реплика приходит блоком из двух строк: прежний текст и новые слова
/// с меткой времени у каждого. Между ними стоят снимки по 10 мс, они только повторяют текст.
abstract final class WebVtt {
  static final _wordTime = RegExp(r'<(\d{2}:\d{2}:\d{2}\.\d+)>');
  static final _bounds = RegExp(r'([\d:.]+)\s+-->\s+([\d:.]+)');
  static const _snapshot = Duration(milliseconds: 50);

  /// Реплики обратно в WebVTT, чтобы хранить их на телефоне.
  static String text(List<Cue> cues) {
    String time(Duration at) {
      String two(int value) => '$value'.padLeft(2, '0');
      return '${two(at.inHours)}:${two(at.inMinutes % 60)}:${two(at.inSeconds % 60)}'
          '.${'${at.inMilliseconds % 1000}'.padLeft(3, '0')}';
    }

    String safe(String text) => text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    return [
      'WEBVTT',
      for (final cue in cues) '${time(cue.start)} --> ${time(cue.end)}\n${safe(cue.text)}',
    ].join('\n\n');
  }

  static List<Cue> read(String text) {
    final blocks = _blocks(text).where((block) => block.end > block.start).toList();
    final isRolling = blocks.any((block) => block.hasWordTimes);
    final cues = [
      for (final block in blocks)
        if (block.hasWordTimes)
          ..._spoken(block)
        else if (!isRolling || block.end - block.start > _snapshot)
          if (_plain(block.lines.join('\n')).trim() case final shown when shown.isNotEmpty)
            Cue(start: block.start, end: block.end, text: shown),
    ]..sort((a, b) => a.start.compareTo(b.start));
    if (!isRolling) return cues;
    // Реплика живёт до появления следующей: без наложений и пустых промежутков.
    return [
      for (final (index, cue) in cues.indexed)
        Cue(
          start: cue.start,
          end: index + 1 < cues.length ? _until(cue, cues[index + 1]) : cue.end,
          text: cue.text,
          wordStarts: cue.wordStarts,
          shownAt: cue.shownAt,
        ),
    ];
  }

  static Duration _until(Cue cue, Cue next) {
    final least = cue.shownAt + const Duration(milliseconds: 10);
    return next.shownAt > least ? next.shownAt : least;
  }

  static List<_Block> _blocks(String text) {
    final blocks = <_Block>[];
    var isOpen = false;
    for (final line in text.split(RegExp(r'\r\n|\r|\n'))) {
      if (line.contains('-->')) {
        final match = _bounds.firstMatch(line);
        final start = _time(match?.group(1)), end = _time(match?.group(2));
        isOpen = start != null && end != null;
        if (start != null && end != null) blocks.add(_Block(start, end));
      } else if (isOpen) {
        // Пустая строка закрывает блок, но YouTube иногда ставит её и перед текстом.
        if (line.trim().isEmpty) {
          isOpen = blocks.last.lines.isEmpty;
        } else {
          blocks.last.lines.add(line);
        }
      }
    }
    return blocks;
  }

  static Duration? _time(String? text) {
    final parts = (text ?? '').split(':').map(double.tryParse).toList();
    if (parts.length < 2 || parts.length > 3 || parts.contains(null)) return null;
    return Duration(milliseconds: (parts.fold(0.0, (sum, part) => sum * 60 + part!) * 1000).round());
  }

  static List<Cue> _spoken(_Block block) {
    // Прежние строки уже показаны прошлыми блоками, новые слова только в последней.
    final line = block.lines.last;
    if (!line.contains(_wordTime)) return const [];
    final words = <String>[], starts = <Duration>[];
    var from = 0, spokenAt = block.start;
    void add(String part) {
      // Метка может накрывать сразу два слова: они начинаются вместе.
      for (final word in _plain(part).split(RegExp(r'\s+')).where((word) => word.isNotEmpty)) {
        words.add(word);
        starts.add(spokenAt < block.start ? block.start : (spokenAt > block.end ? block.end : spokenAt));
      }
    }

    for (final mark in _wordTime.allMatches(line)) {
      add(line.substring(from, mark.start));
      from = mark.end;
      spokenAt = _time(mark.group(1)) ?? spokenAt;
    }
    add(line.substring(from));
    return [
      for (final (from, to) in _groups(starts)) _phrase(words.sublist(from, to), starts.sublist(from, to), block.end),
    ];
  }

  /// Слова одной группы начинаются не дальше этого от первого: группа похожа на фразу и не убегает от звука.
  static const _phraseSpan = Duration(milliseconds: 750);

  /// Насколько раньше последнего слова можно показать всю группу.
  static const _headStart = Duration(milliseconds: 200);

  static Iterable<(int, int)> _groups(List<Duration> starts) sync* {
    var from = 0;
    for (var index = 1; index <= starts.length; index++) {
      if (index < starts.length && starts[index] - starts[from] <= _phraseSpan) continue;
      yield (from, index);
      from = index;
    }
  }

  static Cue _phrase(List<String> words, List<Duration> starts, Duration end) {
    Duration later(Duration a, Duration b) => a > b ? a : b;
    final first = starts.first, last = later(first, end - const Duration(milliseconds: 10));
    final shown = later(first, starts.last - _headStart);
    return Cue(start: first, end: end, text: words.join(' '), wordStarts: starts, shownAt: shown < last ? shown : last);
  }

  static const _symbols = {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' '};

  /// Без разметки `<b>`, `<c.yellow>` и с настоящими знаками вместо `&amp;` и `&#39;`.
  static String _plain(String text) =>
      text.replaceAll(RegExp('<[^>]*>?'), '').replaceAllMapped(RegExp(r'&(?:#x([0-9A-Fa-f]+)|#(\d+)|(\w+));'), (match) {
        final code = int.tryParse(match[1] ?? '', radix: 16) ?? int.tryParse(match[2] ?? '');
        if (code != null && code <= 0x10FFFF) return String.fromCharCode(code);
        return _symbols[match[3]] ?? match[0]!;
      });
}

class _Block {
  _Block(this.start, this.end);
  final Duration start, end;
  final lines = <String>[];
  bool get hasWordTimes => lines.any((line) => line.contains(WebVtt._wordTime));
}
