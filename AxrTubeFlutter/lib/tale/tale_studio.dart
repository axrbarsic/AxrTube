import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../dub/interpreter.dart';
import '../dub/voice_pack.dart';
import '../journal/journal.dart';
import '../stress/stress.dart';
import 'music/mood.dart';
import 'music/music_mix.dart';
import 'tale_language.dart';
import 'tale_link.dart';
import 'tale_reader.dart';
import 'tale_shelf.dart';
import 'tale_text.dart';

enum TaleStage { idle, fetchingLanguage, translating, fetchingVoice, speaking, scoring, filming }

/// Из текста — квадратное видео: перевод, если просили, озвучка и бегущая строка. Всё на самом телефоне.
class TaleStudio extends ChangeNotifier {
  TaleStudio(this._link, this._voice, this._interpreter, this._stress, this.shelf, this._freeSpace) {
    _link.onPart = _tell;
    _voice.addListener(_look);
    _interpreter.addListener(_look);
  }

  /// Больше за раз не берём: около двух часов чтения.
  static const longest = 100000;

  /// Секунда текста — примерно столько знаков; столько байт на секунду уходит на звук и видео.
  static const _pace = 14, _weight = 260000, _spare = 300 * 1000 * 1000;

  final TaleLink _link;
  final VoicePack _voice;
  final Interpreter _interpreter;
  final Stress _stress;
  final Future<int> Function() _freeSpace;
  final TaleShelf shelf;

  TaleStage stage = TaleStage.idle;

  /// Что на экране: он закрывается, а текст остаётся.
  String text = '';
  String? target;

  /// Сделанная часть шага; `null` — пока неизвестно.
  double? part;
  String? problem;
  bool _isStopped = false;

  bool get isBusy => stage != TaleStage.idle;

  /// Сколько голоса ещё не скачано, байты.
  int get missingVoice => _voice.missing;

  Future<String?> _languageOf(String text) async {
    final start = text.length > 2000 ? text.substring(0, 2000) : text;
    final found = await _link.language(start) ?? guessLanguage(start);
    return _interpreter.known(found);
  }

  /// Перевод на [target]; `null` — не вышло или остановили, причина в [problem].
  Future<String?> translate(String text, String target) => _work(() => _translate(text, target));

  /// Готовое видео; [target] — на какой язык перевести сначала, [music] — как в `Settings.taleMusic`.
  Future<File?> film(String text, {required int speaker, String? target, String music = 'none'}) => _work(() async {
    final said = target == null ? text : await _translate(text, target);
    final language = target ?? await _languageOf(text);
    if (!taleLanguages.containsKey(language)) {
      throw const TaleTrouble('На этом языке голос не читает. Выберите перевод');
    }
    await _bringVoice();
    // Без ударений голос тоже читает, поэтому ждём их, но не настаиваем.
    if (language == 'ru' && !_stress.isReady) await _stress.prepare();
    _check();
    return _film(said, language!, speaker, music);
  });

  Future<T?> _work<T>(Future<T> Function() job) async {
    if (isBusy) return null;
    problem = null;
    _isStopped = false;
    try {
      return await job();
    } on _Stopped {
      return null;
    } on TaleTrouble catch (trouble) {
      problem = trouble.text;
    } on Exception catch (error) {
      const AppLog('Tale').error('$stage: $error');
      problem = 'Не вышло. Попробуйте ещё раз';
    } finally {
      _begin(TaleStage.idle);
    }
    return null;
  }

  void stop() {
    _isStopped = true;
    if (stage == TaleStage.fetchingVoice) _voice.stop();
    if (stage == TaleStage.filming) unawaited(_link.stop());
  }

  void _check() {
    if (_isStopped) throw const _Stopped();
  }

  Future<String> _translate(String text, String target) async {
    _begin(TaleStage.translating);
    final paragraphs = _paragraphs(text), source = await _languageOf(text);
    if (source == null) throw const TaleTrouble('Не понял, на каком языке текст');
    if (source == target) return text;
    if (!_interpreter.isReady(source, target)) {
      _begin(TaleStage.fetchingLanguage);
      if (!await _interpreter.prepare(source, target)) {
        _check();
        throw const TaleTrouble('Язык не скачался. Проверьте интернет');
      }
    }
    _check();
    _begin(TaleStage.translating);
    final all = [for (final one in paragraphs) TaleText.sentences(one)];
    final flat = [for (final one in all) ...one], done = <String>[];
    try {
      while (done.length < flat.length) {
        _check();
        final some = await _interpreter.translate(source, flat.skip(done.length).take(6).toList(), target: target);
        if (some == null || some.isEmpty) throw const TaleTrouble('Перевод не вышел');
        done.addAll(some);
        _tell(done.length / flat.length);
      }
    } finally {
      unawaited(_interpreter.rest());
    }
    final rest = done.iterator, glue = wordless.contains(target) ? '' : ' ';
    return [
      for (final one in all) [for (final _ in one) (rest..moveNext()).current.trim()].join(glue),
    ].join('\n\n');
  }

  List<String> _paragraphs(String text) {
    if (text.length > longest) throw const TaleTrouble('Текст слишком длинный. Разделите его на части');
    final paragraphs = TaleText.paragraphs(text);
    if (paragraphs.isEmpty) throw const TaleTrouble('Здесь нет текста');
    return paragraphs;
  }

  Future<void> _bringVoice() async {
    if (_voice.isReady) return;
    _begin(TaleStage.fetchingVoice);
    if (_voice.part == null) {
      await _voice.fetch();
    } else {
      // Голос уже качают на соседнем экране.
      while (_voice.part != null) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    _check();
    if (!_voice.isReady) throw TaleTrouble(_voice.problem ?? 'Голос не скачался');
  }

  Future<File> _film(String text, String language, int speaker, String music) async {
    final lines = TaleText.lines(_paragraphs(text));
    if (await _freeSpace() < text.length ~/ _pace * _weight + _spare) {
      throw const TaleTrouble('На телефоне мало места для такого видео');
    }
    _begin(TaleStage.speaking);
    shelf.prepare();
    try {
      final rate = await _link.open(_voice.path, speaker, shelf.sound.path);
      if (rate == null) throw const TaleTrouble('Голос не запустился');
      final TaleScript script;
      final starts = <int>[];
      try {
        script = await TaleReader(_link, language == 'ru' ? _stress : null).read(
          lines,
          language,
          tail: music == 'none' ? 750 : 3200,
          onLine: (at, part) {
            _check();
            starts.add(at);
            _tell(part);
          },
        );
      } finally {
        await _link.close();
      }
      if (music != 'none') {
        _begin(TaleStage.scoring);
        final told = [
          for (final (index, line) in lines.indexed)
            (at: starts[index], text: line.text, endsParagraph: line.endsParagraph),
        ];
        final mood = Mood.values.asNameMap()[music];
        await _lay(shelf.sound, rate, mood == null ? MoodPlan.of(told) : [(at: 0, mood: mood)], text.length);
        _check();
      }
      _begin(TaleStage.filming);
      final isWhole = await _link.film(script, sound: shelf.sound.path, rate: rate, out: shelf.draft.path);
      if (!isWhole) throw const _Stopped();
      return shelf.accept(lines.first.text);
    } finally {
      shelf.sweep();
    }
  }

  static Future<void> _lay(File sound, int rate, List<MoodTurn> turns, int seed) =>
      Isolate.run(() => MusicMix.lay(sound, rate, turns, seed: seed));

  void _begin(TaleStage next) {
    stage = next;
    part = null;
    _percent = -1;
    notifyListeners();
  }

  int _percent = -1;

  void _tell(double value) {
    final percent = (value * 100).floor();
    if (!isBusy || percent == _percent) return;
    _percent = percent;
    part = value;
    notifyListeners();
  }

  /// Ход закачек ведут сами голос и переводчик.
  void _look() {
    final now = switch (stage) {
      TaleStage.fetchingVoice => _voice.part,
      TaleStage.fetchingLanguage => _interpreter.part,
      _ => null,
    };
    if (now != null) _tell(now);
  }

  Future<void> watch(File film) => _link.watch(film.path);
  Future<void> share(File film) => _link.share(film.path);

  /// `false` — телефон не принял; причина в [problem].
  Future<bool> keep(File film) async {
    try {
      await _link.keep(film.path);
      return true;
    } on Exception catch (error) {
      const AppLog('Tale').error('в галерею: $error');
      return false;
    }
  }

  void remove(File film) {
    if (film.existsSync()) film.deleteSync();
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    _voice.removeListener(_look);
    _interpreter.removeListener(_look);
    super.dispose();
  }
}

class _Stopped implements Exception {
  const _Stopped();
}
