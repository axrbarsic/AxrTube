import 'stress_book.dart';
import 'stress_mind.dart';

/// Расставляет ударения так, как их понимает голос: знаком после ударной гласной. «Е» вместо «ё» исправляет.
class StressMarks {
  StressMarks(this._book, this._mind, Iterable<String> forks)
    : _forks = {for (final line in forks) line.split('|').first.replaceAll('+', ''): line.split('|')};

  static const mark = '\u0301';

  /// Для смысла хватает ближайших слов.
  static const _around = 160;
  static final _word = RegExp('[а-яё]+$mark?', caseSensitive: false);

  final StressBook _book;
  final StressMind _mind;
  final Map<String, List<String>> _forks;

  /// Без [isCareful] слова, где ударение зависит от смысла, остаются как есть, и [isSure] — `false`.
  (String text, bool isSure) set(String text, {bool isCareful = true}) {
    final result = StringBuffer();
    var end = 0, isSure = true;
    for (final match in _word.allMatches(text)) {
      final word = match[0]!, plain = word.toLowerCase();
      // Автор поставил ударение сам, и буква «ё» всегда ударная.
      if (word.endsWith(mark) || plain.contains('ё') || text.startsWith(mark, match.end)) continue;
      final found = _book.find(plain);
      if (found == null) continue;
      var place = found.place;
      if (place == null) {
        final variants = _forks[plain];
        if (variants == null) continue;
        if (!isCareful) {
          isSure = false;
          continue;
        }
        place = _choose(text, match.start, match.end, variants).indexOf('+');
      }
      if (place < 0 || place >= word.length) continue;
      result.write(text.substring(end, match.start + place));
      final letter = word[place];
      result.write(!found.isYo ? '$letter$mark' : (letter == 'Е' ? 'Ё' : 'ё'));
      end = match.start + place + 1;
    }
    return ((result..write(text.substring(end))).toString(), isSure);
  }

  String _choose(String text, int from, int to, List<String> variants) {
    final start = from > _around ? text.indexOf(' ', from - _around) + 1 : 0;
    final stop = text.length - to > _around ? text.lastIndexOf(' ', to + _around) : text.length;
    final left = start > from ? from : start, right = stop < to ? to : stop;
    return _mind.choose(text.substring(left, right), from - left, to - left, variants);
  }
}
