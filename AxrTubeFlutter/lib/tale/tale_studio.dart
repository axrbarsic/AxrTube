import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../dub/interpreter.dart';
import '../dub/voice_pack.dart';
import '../journal/journal.dart';
import '../stress/stress.dart';
import 'tale_desk.dart';
import 'language_guess.dart';
import 'tale_language.dart';
import 'tale_link.dart';
import 'tale_maker.dart';
import 'tale_reader.dart';
import 'tale_shelf.dart';
import 'tale_text.dart';

enum TaleStage { idle, fetchingLanguage, translating, fetchingVoice, speaking, scoring, filming }

/// Из текста — квадратное видео: перевод, если просили, озвучка и бегущая строка. Всё на самом телефоне.
class TaleStudio extends ChangeNotifier {
  TaleStudio(this._link, this._voice, this._interpreter, this._stress, this.shelf, this._desk, this._freeSpace) {
    text = _desk.task?.text ?? '';
    target = _desk.task?.target;
    roles.addAll(_desk.task?.roles ?? const {});
    _voice.addListener(_look);
    _interpreter.addListener(_look);
  }

  /// Больше за раз не берём: около двух часов чтения.
  static const longest = 100000;

  /// Секунда текста — примерно столько знаков; столько байт на секунду уходит на звук и видео.
  static const _pace = 14, _weight = 560000, _spare = 300 * 1000 * 1000;

  final TaleLink _link;
  final VoicePack _voice;
  final Interpreter _interpreter;
  final Stress _stress;
  final Future<int> Function() _freeSpace;
  final TaleShelf shelf;
  final TaleDesk _desk;

  /// Видео готово: человек мог уйти на другой экран.
  void Function(File film)? onReady;

  /// Приложение свёрнуто, и процессор надо беречь; голос ролика важнее, и пока его готовят, ждём.
  bool Function() mustRest = () => false, mustYield = () => false;
  bool isYielding = false;
  static const _nap = Duration(milliseconds: 300), _longest = Duration(seconds: 20);

  TaleStage stage = TaleStage.idle;

  /// Что на экране: он закрывается, а текст остаётся.
  String text = '';
  String? target;

  /// Голоса, которые человек сам дал ролям.
  final roles = <String, int>{};
  void give(String role, int voice) {
    roles[role] = voice;
    notifyListeners();
  }

  /// Сделанная часть шага; `null` — пока неизвестно.
  double? part;
  String? problem;
  bool _isStopped = false;

  /// Сколько ещё займёт этот шаг; `null` — пока непонятно.
  Duration? left;
  final _pass = Stopwatch();
  double _first = 0;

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

  /// Готовое видео; [target] — на какой язык перевести сначала, [music] — как в `Settings.taleMusic`,
  /// [roles] — голоса ролей.
  Future<File?> film(
    String text, {
    required int speaker,
    String? target,
    String music = 'none',
    Map<String, int> roles = const {},
  }) => _work(() async {
    _paragraphs(text);
    if (!taleLanguages.containsKey(target ?? await _languageOf(text))) {
      throw const TaleTrouble('На этом языке голос не читает. Выберите перевод');
    }
    _desk.begin((text: text, speaker: speaker, target: target, music: music, roles: roles));
    return _carry();
  });

  /// Видео начато, но не готово: приложение закрылось, что-то помешало или остановил человек.
  bool get isUnfinished => !isBusy && _desk.task != null;

  /// Продолжает с того места, где остановилось.
  Future<File?> resume() async => isUnfinished ? _work(_carry) : null;

  /// При запуске приложения: продолжить самому. Если прошлые разы обрывались сразу, ждём человека.
  Future<File?> wake() async => _desk.isWilling ? resume() : null;

  /// Незаконченное больше не нужно.
  void forget() {
    if (isBusy) return;
    _desk.clear();
    problem = null;
    notifyListeners();
  }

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

  /// Останавливает, но сделанное остаётся: см. [resume].
  void stop() {
    _desk.hold();
    _halt();
  }

  void _halt() {
    _isStopped = true;
    if (stage == TaleStage.fetchingVoice) _voice.stop();
    if (stage == TaleStage.filming) unawaited(_link.stop());
  }

  void _check() {
    if (_isStopped) throw const _Stopped();
  }

  Future<String> _translate(String text, String target, {TaleLog? log, Iterable<String> roles = const []}) async {
    _begin(TaleStage.translating);
    final paragraphs = _paragraphs(text, roles), source = await _languageOf(text);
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
    // Имена ролей переводить нельзя: по ним находим голоса.
    final cast = [for (final one in paragraphs) TaleText.apart(one, roles)];
    final all = [for (final (_, body) in cast) TaleText.sentences(body)];
    final flat = [for (final one in all) ...one], done = <String>[], watch = Stopwatch()..start();
    for (final (index, row) in (log?.rows ?? const <Map<String, Object?>>[]).indexed) {
      if (index >= flat.length || row['from'] != flat[index]) break;
      done.add(row['to']! as String);
    }
    log?.cut(done.length);
    try {
      while (done.length < flat.length) {
        _check();
        watch.reset();
        final some = await _interpreter.translate(source, flat.skip(done.length).take(6).toList(), target: target);
        if (some == null || some.isEmpty) throw const TaleTrouble('Перевод не вышел');
        for (final one in some) {
          log?.add({'from': flat[done.length], 'to': one});
          done.add(one);
        }
        if (log != null) _desk.progress();
        _tell(done.length / flat.length);
        await _rest(watch.elapsed);
      }
    } finally {
      unawaited(_interpreter.rest());
    }
    final rest = done.iterator, glue = wordless.contains(target) ? '' : ' ';
    return [
      for (final (index, one) in all.indexed)
        '${cast[index].$1 == null ? '' : '${cast[index].$1}: '}'
            '${[for (final _ in one) (rest..moveNext()).current.trim()].join(glue)}',
    ].join('\n\n');
  }

  List<String> _paragraphs(String text, [Iterable<String> roles = const []]) {
    if (text.length > longest) throw const TaleTrouble('Текст слишком длинный. Разделите его на части');
    final paragraphs = TaleText.paragraphs(text, roles: roles);
    if (paragraphs.isEmpty) throw const TaleTrouble('Здесь нет текста');
    return paragraphs;
  }

  void _yield({required bool isYielding}) {
    if (this.isYielding == isYielding) return;
    this.isYielding = isYielding;
    notifyListeners();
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

  /// Всё сделанное лежит на столе, поэтому начинать и продолжать можно одинаково.
  Future<File> _carry() async {
    final task = _desk.task!, roles = task.roles.keys;
    _desk.start();
    final said = task.target == null
        ? task.text
        : await _translate(task.text, task.target!, log: _desk.words, roles: roles);
    final language = task.target ?? await _languageOf(task.text);
    await _bringVoice();
    // Без ударений голос тоже читает, поэтому ждём их, но не настаиваем.
    if (language == 'ru' && !_stress.isReady) await _stress.prepare();
    _check();
    if (await _freeSpace() + _desk.weight < said.length ~/ _pace * _weight + _spare) {
      throw const TaleTrouble('На телефоне мало места для такого видео');
    }
    final lines = TaleText.lines(_paragraphs(said, roles), roles: roles);
    shelf.prepare();
    final maker = TaleMaker(_link, _desk, begin: _begin, tell: _tell, check: _check, rest: _rest);
    final isWhole = await maker.make(lines, language!, _voice.path, language == 'ru' ? _stress : null, shelf.draft);
    if (!isWhole) throw const _Stopped();
    final film = shelf.accept(lines.first.text);
    _desk.clear();
    onReady?.call(film);
    return film;
  }

  /// Свёрнутое приложение iPhone закрывает за долгую работу процессора: работаем пятую часть времени.
  Future<void> _rest(Duration spent) async {
    // Замороженное системой приложение по часам «работало» бы минутами.
    final real = spent < _longest ? spent : _longest;
    for (var left = real * 4; !_isStopped && (mustYield() || left > Duration.zero && mustRest()); left -= _nap) {
      _yield(isYielding: mustYield());
      await Future<void>.delayed(_nap);
    }
    _yield(isYielding: false);
  }

  void _begin(TaleStage next) {
    stage = next;
    part = null;
    left = null;
    _percent = -1;
    notifyListeners();
  }

  int _percent = -1;

  void _tell(double value) {
    final percent = (value * 100).floor();
    if (!isBusy || percent == _percent) return;
    if (_percent < 0) {
      _first = value;
      _pass
        ..reset()
        ..start();
    } else if (_pass.elapsed > const Duration(seconds: 8) && value > _first) {
      left = _pass.elapsed * ((1 - value) / (value - _first));
    }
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
    _halt();
    _voice.removeListener(_look);
    _interpreter.removeListener(_look);
    super.dispose();
  }
}

class _Stopped implements Exception {
  const _Stopped();
}
