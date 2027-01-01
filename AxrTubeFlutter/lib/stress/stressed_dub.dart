import 'dart:async';

import '../dub/dub_link.dart';
import '../dub/phrases.dart';
import '../dub/voice_piece.dart';
import 'stress.dart';

/// Голос роликов с ударениями. Остальные о них не знают: стенограмма и субтитры остаются без знаков.
class StressedDub implements DubLink {
  StressedDub(this._voice, this._stress);

  /// Спорные слова уточняем понемногу: голос начинает, не дожидаясь.
  static const _portion = 4;

  final DubLink _voice;
  final Stress _stress;

  /// Меняется, когда ролик сменился или голос остановили: старые знаки уже никому не нужны.
  int _turn = 0;

  @override
  Future<bool> start(String id, String folder, int speaker, List<Phrase> phrases, {bool isAway = false}) async {
    final turn = ++_turn;
    // Голос включён, а словаря ещё нет: скачается сам и пригодится следующим фразам.
    if (!_stress.isReady) unawaited(_stress.prepare());
    final quick = await _stress.set([for (final one in phrases) one.text], isCareful: false);
    if (turn != _turn) return true;
    final isOn = await _voice.start(id, folder, speaker, _with(phrases, quick.texts), isAway: isAway);
    if (isOn) {
      final hard = {
        for (final (index, one) in phrases.indexed)
          if (!quick.areSure[index]) index: one.text,
      };
      unawaited(_refine(id, turn, hard));
    }
    return isOn;
  }

  Future<void> _refine(String id, int turn, Map<int, String> hard) async {
    final places = [...hard.keys];
    for (var from = 0; from < places.length && turn == _turn; from += _portion) {
      await add(id, {for (final place in places.skip(from).take(_portion)) place: hard[place]!});
    }
  }

  static List<Phrase> _with(List<Phrase> phrases, List<String> texts) => [
    for (final (index, one) in phrases.indexed) (start: one.start, end: one.end, text: texts[index]),
  ];

  @override
  Future<void> add(String id, Map<int, String> texts) async {
    final turn = _turn, places = [...texts.keys], done = await _stress.set([...texts.values]);
    if (turn != _turn) return;
    await _voice.add(id, {for (final (index, place) in places.indexed) place: done.texts[index]});
  }

  /// Услышанные фразы приходят пустыми: текст даст перевод.
  @override
  Future<void> more(String id, List<Phrase> phrases) => _voice.more(id, phrases);

  @override
  Future<void> cast(String id, Map<int, int> voices, {required bool isWhole}) =>
      _voice.cast(id, voices, isWhole: isWhole);

  @override
  Future<void> stop() {
    _turn++;
    return _voice.stop();
  }

  @override
  Future<void> hold({required bool isNeeded}) => _voice.hold(isNeeded: isNeeded);
  @override
  Future<void> place(String id, Duration position, {required bool isPlaying}) =>
      _voice.place(id, position, isPlaying: isPlaying);
  @override
  Future<List<String>?> translate(String folder, String language, String target, List<String> texts) =>
      _voice.translate(folder, language, target, texts);
  @override
  Future<void> rest() => _voice.rest();
  @override
  Future<String?> blob(String path) => _voice.blob(path);
  @override
  Future<String?> hash(String path) => _voice.hash(path);
  @override
  set onNews(void Function(DubNews news) listener) => _voice.onNews = listener;
  @override
  set onPiece(void Function(String id, VoicePiece piece) listener) => _voice.onPiece = listener;
}
