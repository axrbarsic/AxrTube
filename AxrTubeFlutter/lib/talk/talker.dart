import 'dart:async';

import 'package:flutter/foundation.dart';

import '../journal/journal.dart';
import 'remark.dart';
import 'talk_link.dart';
import 'talk_options.dart';
import 'talk_packs.dart';
import 'talk_shelf.dart';
import 'talk_voice.dart';

enum TalkState { idle, fetching, starting, listening, finishing }

/// Переводчик: слушает людей вокруг, переводит сказанное и читает перевод вслух. Всё на самом телефоне.
class Talker extends ChangeNotifier {
  Talker(
    this._link,
    this.packs,
    this.options,
    this.shelf, {
    required int Function() favourite,
    required this._onNotice,
    required this._onListen,
  }) {
    voice = TalkVoice(_link, packs, favourite, onChange: notifyListeners);
    _link.onNews = _hear;
    for (final source in _sources) {
      source.addListener(notifyListeners);
    }
  }

  static const _log = AppLog('Talk');

  /// Столько ждём, пока станет ясно, кто говорил.
  static const _doubt = Duration(milliseconds: 2500);

  final TalkLink _link;
  final TalkPacks packs;
  final TalkOptions options;
  final TalkShelf shelf;
  late final TalkVoice voice;

  final void Function(String text) _onNotice;

  /// Перед записью: замолчать ролику.
  final void Function() _onListen;
  late final _sources = <Listenable>[packs.ears, packs.interpreter, packs.voice, packs.crowd, options];

  TalkState state = TalkState.idle;
  TalkTale? tale;
  TalkLog _said = TalkLog((language) => language);

  /// Громкость меняется десять раз в секунду, остальной экран от неё не зависит.
  final level = ValueNotifier<double>(0);

  /// Людей различаем прямо сейчас.
  bool knowsPeople = false;

  /// Куда идёт диктовка; `null` — это разговор, а не диктовка.
  void Function(String text)? _dictation;
  bool get isDictation => _dictation != null;

  /// Язык, на котором человек сам обещал говорить.
  String? only;
  int _lost = 0;
  bool _isTranslating = false;

  /// Не выяснилось, кто говорил, — читаем и так.
  Timer? _later;
  final _deaf = <String>{};

  List<Remark> get remarks => tale?.remarks ?? const [];
  Draft? get draft => _said.draft;
  bool get isIdle => state == TalkState.idle;

  void _show(TalkState next) {
    state = next;
    if (next == TalkState.idle) level.value = 0;
    notifyListeners();
  }

  /// Начинает слушать. [only] — только этот язык. [dictation] — слова отдать сюда и не переводить.
  Future<void> start({String? only, void Function(String text)? dictation}) async {
    if (!isIdle) return;
    this.only = only;
    _dictation = dictation;
    voice.hush();
    _show(TalkState.fetching);
    final isReady = await packs.bring(
      only: only,
      isDictation: isDictation,
      isWanted: () => state == TalkState.fetching,
    );
    if (state != TalkState.fetching) return;
    if (!isReady) {
      _onNotice(packs.voice.problem ?? 'Не скачалось. Проверьте интернет и попробуйте ещё раз');
      return _show(TalkState.idle);
    }
    _show(TalkState.starting);
    _onListen();
    _said = TalkLog(isDictation ? (language) => language : packs.targetOf);
    _lost = 0;
    if (!isDictation) {
      tale = shelf.begin(options.mode);
      voice
        ..begin()
        ..isApart = options.hasHeadphones;
    }
    final languages = packs.spoken(only: only), hasPeople = !isDictation && packs.wantsPeople && packs.crowd.isFit;
    if (hasPeople) packs.crowd.begin();
    _log.notice('[talk] ${options.mode.name}: ${languages.join(' ')}, людей ${hasPeople ? 'различаю' : 'не различаю'}');
    try {
      await _link.start((
        folder: packs.ears.path,
        languages: {for (final language in languages) language: packs.ears.modelOf(language)!},
        people: hasPeople ? packs.crowd.model : '',
        // В диалоге человек думает над словами, а в эфире перевод нужен быстрее.
        patience: Duration(milliseconds: options.mode == TalkMode.live && !isDictation ? 900 : 1300),
        isQuiet: options.isQuiet,
        withoutNoise: options.withoutNoise,
      ));
    } on Exception catch (error) {
      _hear(TalkOver('$error'));
    }
  }

  /// Другое занятие начинается с чистого листа, прошлое остаётся в истории.
  void turn(TalkMode mode) {
    voice.hush();
    shelf.save();
    tale = null;
    options.mode = mode;
  }

  void stop() {
    switch (state) {
      case TalkState.fetching:
        packs.voice.stop();
        _dictation = null;
        _show(TalkState.idle);
      case TalkState.starting || TalkState.listening:
        _show(TalkState.finishing);
        unawaited(_link.stop());
      case TalkState.idle || TalkState.finishing:
    }
  }

  void _hear(TalkNews news) {
    switch (news) {
      case TalkListening(knowsPeople: final people):
        knowsPeople = people;
        if (state == TalkState.starting) _show(TalkState.listening);
      case TalkLevel(level: final now, :final lost):
        if (state == TalkState.listening) level.value = now;
        if (lost > _lost) _log.notice('[talk] не успеваю, потеряно кусков $lost');
        _lost = lost;
      case TalkLines(:final lines):
        _take(lines);
      case TalkDenied():
        _onNotice('Без микрофона перевести речь не выйдет. Разрешите его в настройках телефона');
        _finish();
      case TalkOver(:final trouble):
        if (trouble != null) {
          _log.error('[talk] $trouble');
          _onNotice('Не вышло слушать: $trouble');
        }
        _finish();
    }
  }

  void _finish() {
    if (isIdle) return;
    packs.crowd.end();
    _said.draft = null;
    _said.isGoing = false;
    _dictation = null;
    _show(TalkState.idle);
    remarks.forEach(_offer);
    shelf.save();
  }

  void _take(String lines) {
    final fresh = _said.read(lines);
    if (_said.heights.isNotEmpty) packs.crowd.prove();
    if (_dictation case final dictation?) {
      for (final remark in fresh) {
        if (!remark.isSpoken) dictation(remark.original);
        remark.isSpoken = true;
      }
      return notifyListeners();
    }
    for (final remark in fresh) {
      if (!remarks.contains(remark)) {
        tale?.remarks.add(remark);
        if (options.keepsSound) unawaited(_record(remark));
        _later?.cancel();
        _later = Timer(_doubt, () => remarks.forEach(_offer));
      }
    }
    if (fresh.isNotEmpty) {
      shelf.touch();
      unawaited(_translate());
    }
    remarks.forEach(_offer);
    notifyListeners();
  }

  Future<void> _record(Remark remark) async {
    final tale = this.tale!, name = '${remark.id}.wav';
    final isKept = await _link.keep(remark.parts.first.from, remark.parts.last.to, '${tale.folder.path}/$name');
    if (isKept) remark.record = name;
    shelf.touch();
  }

  /// Переводит по очереди всё, что ещё не переведено.
  Future<void> _translate() async {
    if (_isTranslating) return;
    _isTranslating = true;
    try {
      while (true) {
        final remark = remarks.where((one) => !one.isTranslated && one.failures < 2).firstOrNull;
        if (remark == null) break;
        final parts = [
          for (final part in remark.parts)
            if (part.translated == null) part,
        ];
        final done = await _put([for (final part in parts) part.text], remark.language, remark.target);
        if (done == null) {
          remark.failures++;
        } else {
          for (final (index, part) in parts.indexed) {
            part.translated = done[index];
          }
        }
        _offer(remark);
        shelf.touch();
        notifyListeners();
      }
    } finally {
      _isTranslating = false;
    }
  }

  Future<List<String>?> _put(List<String> texts, String from, String to) async {
    final interpreter = packs.interpreter;
    try {
      if (!interpreter.isReady(from, to)) {
        final pair = '$from-$to';
        if (_deaf.add(pair)) _onNotice('Докачиваю язык: ${TalkPacks.nameOf(from).toLowerCase()}, один раз');
        if (!await interpreter.prepare(from, to)) return null;
      }
      final done = await interpreter.translate(from, texts, target: to);
      return done?.length == texts.length ? done : null;
    } on Exception catch (error) {
      _log.error('[talk] перевод $from→$to: $error');
      return null;
    }
  }

  /// Читает вслух, когда пора: переведено, известно кто говорил, и никого не перебиваем.
  void _offer(Remark remark) {
    if (remark.isSpoken || remark.isNative || !remark.isTranslated) return;
    if (!options.isAloud || !packs.canSay(remark.target) || !packs.voice.isReady) return;
    final isSure = !knowsPeople || remark.knowsPeople || DateTime.now().difference(remark.heardAt) >= _doubt;
    if (!isSure || _said.isGoing && !options.hasHeadphones) return;
    remark.isSpoken = true;
    voice.say(remark, _said.heights);
  }

  /// Человек попросил прочитать.
  Future<void> repeat(Remark remark) async {
    if (voice.now == remark) return voice.hush();
    if (!packs.voice.isReady && !await packs.bringVoice()) return _onNotice('Голос не скачался');
    voice
      ..hush()
      ..say(remark, _said.heights);
  }

  /// Экран закрыли или приложение свернули.
  void leave() {
    stop();
    _later?.cancel();
    voice.hush();
    unawaited(_link.rest());
    unawaited(packs.interpreter.rest());
    shelf.save();
  }

  @override
  void dispose() {
    leave();
    for (final source in _sources) {
      source.removeListener(notifyListeners);
    }
    level.dispose();
    super.dispose();
  }
}
