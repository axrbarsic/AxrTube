import '../stress/stress.dart';
import 'tale_link.dart';
import 'tale_text.dart';
import 'word_clock.dart';

/// Причина, которую покажем человеку.
class TaleTrouble implements Exception {
  const TaleTrouble(this.text);
  final String text;
}

/// Читает текст вслух фраза за фразой и запоминает, когда прозвучало каждое слово.
class TaleReader {
  TaleReader(this._link, this._stress);

  final TaleLink _link;

  /// Ударения нужны только русскому.
  final Stress? _stress;

  /// [tail] — тишина в самом конце. [onLine] — когда началась фраза и какая часть текста прочитана.
  Future<TaleScript> read(
    List<TaleLine> lines,
    String language, {
    required int tail,
    required void Function(int at, double part) onLine,
  }) async {
    final TaleScript script = (texts: [], times: [], joined: [], starts: []);
    // Вдох перед первым словом.
    await _link.say('', language: language, speed: 1, pause: 350);
    var isNew = true;
    for (final (index, line) in lines.indexed) {
      final (speed, pause) = manner(line);
      final isLast = index == lines.length - 1;
      final text = (await _stress?.set([line.text]))?.texts.single ?? line.text;
      final said = await _link.say(text, language: language, speed: speed, pause: isLast ? tail : pause);
      if (said == null) throw const TaleTrouble('Голос сбился. Попробуйте ещё раз');
      final starts = WordClock.starts(line.words, said.length, said.gaps);
      for (final (place, word) in line.words.indexed) {
        if (word.isJoined) script.joined.add(script.texts.length);
        if (isNew) script.starts.add(script.texts.length);
        script.texts.add(word.text);
        script.times.add(said.at + starts[place]);
        isNew = false;
      }
      isNew = line.endsParagraph;
      onLine(said.at, (index + 1) / lines.length);
    }
    return script;
  }

  /// Живость чтения: восклицание быстрее, многоточие медленнее, после абзаца вдох длиннее.
  static (double speed, int pause) manner(TaleLine line) {
    final end = RegExp(r'[!?…。！？.]+["»”)]*$').stringMatch(line.text) ?? '';
    final isSlow = end.contains('…') || end.contains('...');
    final speed = isSlow
        ? 0.94
        : end.contains(RegExp('[!！]'))
        ? 1.06
        : 1.0;
    // Предложение разрезано на части: внутри него долго не молчим.
    final pause = end.isEmpty
        ? 160
        : isSlow
        ? 520
        : 320;
    return (speed, line.endsParagraph ? 750 : pause);
  }
}
