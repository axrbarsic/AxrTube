import '../transcript/web_vtt.dart';

/// Слова, расслышанные телефоном: по одному в строке, со своим временем.
abstract final class Heard {
  static const _enough = 45;
  static final _isEnd = RegExp(r'[.!?…。！？؟।]["»)」]?$'), _isStop = RegExp(r'[,;:—、，]$');

  /// Собирает из слов реплики длиной в строку, не разрывая предложений без нужды.
  static List<Cue> read(String lines) {
    final cues = <Cue>[], starts = <Duration>[];
    var text = '', end = Duration.zero, isLoose = true;
    void finish() {
      if (text.isNotEmpty) {
        // Место каждого слова полезно, только если слова разделены пробелами.
        cues.add(Cue(start: starts.first, end: end, text: text, wordStarts: isLoose ? [...starts] : null));
      }
      text = '';
      starts.clear();
      isLoose = true;
    }

    for (final line in lines.split('\n')) {
      if (line.split('\t') case [final from, final to, final join, final word] when word.trim().isNotEmpty) {
        final start = int.tryParse(from), last = int.tryParse(to);
        if (start == null || last == null) continue;
        final isJoined = join == '1' && text.isNotEmpty;
        if (isJoined || word.trim().contains(' ')) isLoose = false;
        text = text.isEmpty || isJoined ? '$text${word.trim()}' : '$text ${word.trim()}';
        starts.add(Duration(milliseconds: start));
        end = Duration(milliseconds: last > start ? last : start);
        final isBreak = text.length > _enough / 2 && _isStop.hasMatch(text);
        if (isBreak || _isEnd.hasMatch(text) || text.length > _enough) finish();
      }
    }
    finish();
    return cues;
  }
}
