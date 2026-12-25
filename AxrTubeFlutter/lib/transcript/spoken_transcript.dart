import 'web_vtt.dart';

/// Слово и момент, когда его произносят.
typedef SpokenWord = ({String text, Duration start});

/// Фраза бегущей стенограммы: одна–три строки на экране.
class SpokenLine {
  const SpokenLine(this.words);
  final List<SpokenWord> words;

  Duration get start => words.first.start;

  /// Какое слово звучит; -1, пока фраза не началась.
  int wordAt(Duration time) => words.lastIndexWhere((word) => word.start <= time);
}

/// Реплики субтитров, разложенные по словам и собранные во фразы.
abstract final class SpokenTranscript {
  /// Длиннее этого фраза не помещается в три строки; точка заканчивает фразу, если в ней уже есть что показать.
  static const _longest = 80, _sentence = 28;

  /// Молчание, после которого начинается новая фраза.
  static const _pause = Duration(milliseconds: 2200);

  static List<SpokenLine> lines(List<Cue> cues) {
    final lines = <SpokenLine>[];
    var words = <SpokenWord>[], length = 0;
    void flush() {
      if (words.isNotEmpty) lines.add(SpokenLine(words));
      words = [];
      length = 0;
    }

    for (final word in cues.expand(_words)) {
      if (words.lastOrNull case final last?) {
        final isEnded = RegExp(r'[.!?…]$').hasMatch(last.text) && length >= _sentence;
        if (isEnded || length + word.text.length > _longest || word.start - last.start > _pause) flush();
      }
      words.add(word);
      length += word.text.length + 1;
    }
    flush();
    return lines;
  }

  /// Последняя фраза, которая уже началась; -1 — ещё ни одна.
  static int lineAt(List<SpokenLine> lines, Duration time) {
    var low = 0, high = lines.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      lines[middle].start <= time ? low = middle + 1 : high = middle;
    }
    return low - 1;
  }

  /// Время слов известно только у распознанной речи. У авторских субтитров оно делится
  /// внутри реплики по длине слов: чем длиннее слово, тем дольше оно звучит.
  static List<SpokenWord> _words(Cue cue) {
    final texts = [...cue.text.split(RegExp(r'\s+')).where((text) => text.isNotEmpty)];
    if (cue.wordStarts case final starts? when starts.length == texts.length) {
      return [for (final (place, text) in texts.indexed) (text: text, start: starts[place])];
    }
    final total = texts.fold(0, (sum, text) => sum + text.length + 1);
    // Последнее слово долго висеть не должно: медленнее 9 знаков в секунду не говорят.
    final said = Duration(milliseconds: total * 1000 ~/ 9), shown = cue.end - cue.start;
    final span = said < shown ? said : shown;
    var passed = 0;
    return [
      for (final text in texts)
        (text: text, start: cue.start + span * ((passed += text.length + 1) - text.length - 1) ~/ total),
    ];
  }
}
