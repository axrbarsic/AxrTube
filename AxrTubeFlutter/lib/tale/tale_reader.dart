import '../stress/stress.dart';
import 'tale_desk.dart';
import 'tale_link.dart';
import 'tale_text.dart';
import 'word_clock.dart';

/// Причина, которую покажем человеку.
class TaleTrouble implements Exception {
  const TaleTrouble(this.text);
  final String text;
}

/// Озвучка целиком: слова для экрана, начала фраз и частота звука.
typedef TaleTold = ({TaleScript script, List<int> starts, int rate});

/// Читает текст вслух фраза за фразой и запоминает, когда прозвучало каждое слово.
class TaleReader {
  TaleReader(this._link, this._desk, this._stress);

  /// Вдох перед первым словом.
  static const _breath = 350;

  final TaleLink _link;
  final TaleDesk _desk;

  /// Ударения нужны только русскому.
  final Stress? _stress;

  /// [speaker] — голос рассказчика, [roles] — голоса ролей. [tail] — тишина в самом конце. [onLine] — какая часть текста прочитана и сколько заняла фраза.
  Future<TaleTold> read(
    List<TaleLine> lines,
    String language, {
    required String voice,
    required int speaker,
    required Map<String, int> roles,
    required int tail,
    required Future<void> Function(double part, Duration spent) onLine,
  }) async {
    final log = _desk.said, texts = ['', for (final line in lines) line.text];
    log.cut(_kept(log.rows, texts));
    if (log.rows.length < texts.length) {
      if (_desk.mixed.existsSync()) _desk.mixed.deleteSync();
      final rate = await _link.open(voice, speaker, _desk.sound.path, from: log.rows.lastOrNull?['end'] as int? ?? 0);
      if (rate == null) throw const TaleTrouble('Голос не запустился');
      final watch = Stopwatch()..start();
      try {
        for (var place = log.rows.length; place < texts.length; place++) {
          watch.reset();
          final line = place == 0 ? null : lines[place - 1];
          final (speed, pause) = line == null ? (1.0, _breath) : manner(line);
          final marked = line == null ? '' : (await _stress?.set([line.text]))?.texts.single ?? line.text;
          final said = await _link.say(
            marked,
            language: language,
            speed: speed,
            pause: place == lines.length ? tail : pause,
            speaker: roles[line?.role] ?? speaker,
          );
          if (said == null) throw const TaleTrouble('Голос сбился. Попробуйте ещё раз');
          log.add({
            'text': texts[place],
            'at': said.at,
            'length': said.length,
            'gaps': [
              for (final (from, to) in said.gaps) ...[from, to],
            ],
            'end': said.end,
            'rate': rate,
          });
          _desk.progress();
          await onLine(place / lines.length, watch.elapsed);
        }
      } finally {
        await _link.close();
      }
    }
    return _told(lines, log.rows);
  }

  /// Сколько фраз с прошлого раза годится: тот же текст, и звук на месте.
  int _kept(List<Map<String, Object?>> rows, List<String> texts) {
    // Звук с музыкой готов только после всех фраз.
    final has = _desk.mixed.existsSync()
        ? _desk.mixed.lengthSync()
        : _desk.sound.existsSync()
        ? _desk.sound.lengthSync()
        : 0;
    var count = 0;
    while (count < rows.length && count < texts.length) {
      final row = rows[count];
      if (row['text'] != texts[count] || row['end']! as int > has) break;
      count++;
    }
    // Звук с музыкой дописать нельзя: не сошлось хоть что-то — читаем с начала.
    return count < texts.length && _desk.mixed.existsSync() && !_desk.sound.existsSync() ? 0 : count;
  }

  static TaleTold _told(List<TaleLine> lines, List<Map<String, Object?>> rows) {
    final TaleScript script = (texts: [], times: [], joined: [], starts: []);
    var isNew = true;
    for (final (index, line) in lines.indexed) {
      final row = rows[index + 1], at = row['at']! as int, gaps = (row['gaps']! as List).cast<int>();
      final starts = WordClock.starts(line.words, row['length']! as int, [
        for (var place = 0; place + 1 < gaps.length; place += 2) (gaps[place], gaps[place + 1]),
      ]);
      for (final (place, word) in line.words.indexed) {
        if (word.isJoined) script.joined.add(script.texts.length);
        if (isNew) script.starts.add(script.texts.length);
        script.texts.add(word.text);
        script.times.add(at + starts[place]);
        isNew = false;
      }
      isNew = line.endsParagraph;
    }
    return (
      script: script,
      starts: [for (final row in rows.skip(1)) row['at']! as int],
      rate: rows.first['rate']! as int,
    );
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
