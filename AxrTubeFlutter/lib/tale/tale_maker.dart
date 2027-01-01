import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import '../stress/stress.dart';
import 'music/mood.dart';
import 'music/music_mix.dart';
import 'tale_desk.dart';
import 'tale_link.dart';
import 'tale_reader.dart';
import 'tale_studio.dart';
import 'tale_text.dart';

/// Озвучка, музыка и видео. Каждый шаг берёт со стола уже сделанное и доделывает остальное.
class TaleMaker {
  TaleMaker(this._link, this._desk, {required this.begin, required this.tell, required this.check, required this.rest});

  /// Столько видео теряется при обрыве, миллисекунды.
  static const piece = 20000;

  final TaleLink _link;
  final TaleDesk _desk;
  final void Function(TaleStage stage) begin;
  final void Function(double part) tell;

  /// Бросает исключение, если остановили.
  final void Function() check;

  /// Передышка для свёрнутого приложения: сколько длилась работа.
  final Future<void> Function(Duration spent) rest;

  /// `false` — остановили.
  Future<bool> make(List<TaleLine> lines, String language, String voice, Stress? stress, File out) async {
    final task = _desk.task!, hasMusic = task.music != 'none';
    begin(TaleStage.speaking);
    final told = await TaleReader(_link, _desk, stress).read(
      lines,
      language,
      voice: voice,
      speaker: task.speaker,
      roles: task.roles,
      tail: hasMusic ? 3200 : 750,
      onLine: (part, spent) async {
        tell(part);
        await rest(spent);
        check();
      },
    );
    if (hasMusic && !_desk.mixed.existsSync()) {
      begin(TaleStage.scoring);
      await rest(Duration.zero);
      check();
      final mood = Mood.values.asNameMap()[task.music];
      final turns = mood == null
          ? MoodPlan.of([
              for (final (index, line) in lines.indexed)
                (at: told.starts[index], text: line.text, endsParagraph: line.endsParagraph),
            ])
          : [(at: 0, mood: mood)];
      await _lay(_desk.sound, _desk.mixed, told.rate, turns, task.text.length);
      _desk.progress();
      check();
    }
    // С музыкой голос сам по себе больше не нужен, а весит много.
    if (hasMusic && _desk.sound.existsSync()) _desk.sound.deleteSync();
    begin(TaleStage.filming);
    return _film(told.script, hasMusic ? _desk.mixed : _desk.sound, told.rate, out);
  }

  Future<bool> _film(TaleScript script, File sound, int rate, File out) async {
    final whole = sound.lengthSync() ~/ 2 * 1000 ~/ rate, count = max(1, (whole / piece).ceil());
    var done = 0;
    _link.onPart = (part) => tell((done + part) / (count + 1));
    _desk.openParts();
    for (; done < count; done++) {
      check();
      final ready = _desk.part(done);
      if (ready.existsSync()) continue;
      await rest(Duration.zero);
      check();
      final from = done * piece,
          isWhole = await _link.film(
            script,
            sound: sound.path,
            rate: rate,
            from: from,
            to: from + piece,
            out: _desk.draft.path,
          );
      if (!isWhole) return false;
      _desk.draft.renameSync(ready.path);
      _desk.progress();
    }
    check();
    return _link.join(
      [for (var number = 0; number < count; number++) _desk.part(number).path],
      piece: piece,
      sound: sound.path,
      rate: rate,
      out: out.path,
    );
  }

  static Future<void> _lay(File sound, File out, int rate, List<MoodTurn> turns, int seed) =>
      Isolate.run(() => MusicMix.lay(sound, out, rate, turns, seed: seed));
}
