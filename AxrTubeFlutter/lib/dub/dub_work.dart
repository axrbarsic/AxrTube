import 'dart:async';
import 'dart:io';

import '../feed/video.dart';
import '../journal/journal.dart';
import '../transcript/transcripts.dart';
import '../transcript/web_vtt.dart';
import 'dub_cast.dart';
import 'dub_link.dart';
import 'dub_words.dart';
import 'ears.dart';
import 'interpreter.dart';
import 'live_translation.dart';
import 'phrases.dart';

enum DubStage {
  /// Голос сейчас не нужен.
  idle,
  preparing,

  /// Докачивает переводчик или распознавание.
  fetching,

  /// Субтитров нет: телефон сам слушает, что говорят.
  hearing,
  speaking,

  /// Разобрать или перевести речь не вышло.
  noText,

  /// Ролик и так на русском.
  native,

  /// Телефон не успевает за роликом.
  slow,
  failed,
}

/// Чем работает голос и кому рассказывает.
class DubTools {
  const DubTools({
    required this.transcripts,
    required this.link,
    required this.words,
    required this.place,
    required this.show,
    required this.notice,
    required this.isNative,
    this.interpreter,
    this.ears,
    this.cast,
  });

  final Transcripts transcripts;
  final DubLink link;
  final DubWords words;
  final Duration Function() place;
  final void Function(DubStage stage) show;
  final void Function(String text) notice;
  final bool Function(String id) isNative;
  final Interpreter? interpreter;
  final Ears? ears;

  /// Кто какую фразу говорит; `null` — голос на всех один.
  final DubCast? Function(String id)? cast;
}

/// Работа над одним роликом: где взять текст, чем перевести и как отдать голосу.
class DubWork {
  DubWork(this._video, this._tools, {required this._folder, required this._speaker, this._isAway = false});

  static const _log = AppLog('Dub');

  final Video _video;
  final DubTools _tools;
  final String _folder;
  final int _speaker;

  /// Ролик идёт на телевизоре: голос готовим здесь, а звучит он там.
  final bool _isAway;
  LiveTranslation? _translation;
  bool _isOn = true, _isHearing = false;
  late final DubCast? _cast = _tools.cast?.call(_video.id);

  String get _id => _video.id;

  void stop() {
    if (!_isOn) return;
    _isOn = false;
    _cast?.stop();
    if (_isHearing) _tools.ears?.stop();
    if (_translation case final old?) {
      old.stop();
      unawaited(_tools.interpreter?.rest());
    }
  }

  void _show(DubStage stage) {
    if (_isOn) _tools.show(stage);
  }

  void _refuse(String reason, String notice) {
    if (!_isOn) return;
    stop();
    unawaited(_tools.link.stop());
    _tools.words.clear();
    _log.notice('[dub] $_id: $reason');
    _tools.notice(notice);
    _tools.show(DubStage.noText);
  }

  Future<void> run() async {
    if (_tools.isNative(_id)) return _show(DubStage.native);
    try {
      final cues = await _written();
      if (!_isOn) return;
      if (cues == null) return await _listen();
      if (_tools.isNative(_id)) return _show(DubStage.native);
      final phrases = Phrases.of(cues);
      if (!_isReadable(phrases)) return await _translateAll(phrases);
      _tools.words.begin(_id, phrases);
      if (!await _tools.link.start(_id, _folder, _speaker, phrases, isAway: _isAway) && _isOn) {
        _log.error('[dub] $_id: плеер не готов');
        return _show(DubStage.failed);
      }
      _cast?.begin();
      await _castWritten(phrases);
    } on Exception catch (error) {
      _refuse('$error', 'Не вышло перевести этот ролик, звучит оригинал');
    }
  }

  /// Субтитры ролика; `null` — их нет, но есть кому слушать.
  Future<List<Cue>?> _written() async {
    final transcripts = _tools.transcripts;
    try {
      final cues = await transcripts.of(_id);
      if (_tools.interpreter != null || _isReadable(Phrases.of(cues))) return cues;
      await transcripts.settled(_id);
      return await transcripts.of(_id);
    } on Exception catch (error) {
      if (_tools.ears == null || _tools.interpreter == null) rethrow;
      _log.notice('[dub] $_id: слушаю сам: $error');
      return null;
    }
  }

  Future<void> _translateAll(List<Phrase> phrases) async {
    final transcripts = _tools.transcripts, told = transcripts.languageOf(_id) ?? transcripts.spokenIn(_id) ?? 'en';
    final language = await _interpret(told);
    if (language == null || !_isOn) return;
    if (phrases.isEmpty) return _refuse('фраз нет', 'Перевода у ролика нет, звучит оригинал');
    _show(DubStage.preparing);
    final speech = _speak(language, phrases);
    unawaited(_castWritten(phrases));
    await speech;
  }

  /// У субтитров звука под рукой нет: берём его отдельно, только чтобы узнать говорящих.
  Future<void> _castWritten(List<Phrase> phrases) async {
    final cast = _cast, ears = _tools.ears;
    if (cast == null || ears == null || !_isOn) return;
    cast.more(phrases);
    File? sound;
    try {
      sound = await ears.take(_video, isCancelled: () => !_isOn);
    } on Exception catch (error) {
      _log.notice('[dub] $_id: звук для голосов не скачался: $error');
    }
    if (_isOn) await cast.run(sound);
  }

  /// Готовит переводчик с этого языка; `null` — не вышло, и об этом уже сказано.
  Future<String?> _interpret(String told) async {
    final interpreter = _tools.interpreter, language = interpreter?.known(told);
    if (interpreter == null || language == null || language == 'ru') {
      _refuse('нечем перевести, язык $told', 'Перевода у ролика нет, звучит оригинал');
      return null;
    }
    if (interpreter.isReady(language)) return language;
    _show(DubStage.fetching);
    _tools.notice('Докачиваю переводчик, ${_megabytes(interpreter.missing(language))}, один раз');
    if (await interpreter.prepare(language)) return language;
    _refuse('переводчик не скачан', 'Переводчик не скачался, звучит оригинал');
    return null;
  }

  static String _megabytes(int bytes) => '${(bytes / 1000000).ceil()} МБ';

  /// Голос начинает сразу, а перевод подаётся ему по ходу ролика. [isGrowing] — фразы ещё прибавятся.
  Future<void> _speak(String language, List<Phrase> phrases, {bool isGrowing = false}) async {
    final interpreter = _tools.interpreter!, link = _tools.link, words = _tools.words;
    final blank = _blank(phrases);
    words.begin(_id, blank);
    final translation = _translation = LiveTranslation(
      phrases,
      translate: (texts) => interpreter.translate(language, texts),
      place: _tools.place,
      give: (fresh) {
        unawaited(link.add(_id, fresh));
        words.tell(fresh, _tools.place());
      },
      isGrowing: isGrowing,
    );
    final hasStarted = await link.start(_id, _folder, _speaker, blank, isAway: _isAway);
    if (!hasStarted) throw const FormatException('плеер не готов');
    _cast?.begin();
    final whole = await translation.run();
    if (whole == null || !_isOn) return;
    words.show();
    unawaited(interpreter.rest());
    _log.notice('[dub] $_id: переведён целиком, фраз ${whole.length}');
    _tools.transcripts.keepRussian(_id, [for (final one in whole) Cue(start: one.start, end: one.end, text: one.text)]);
  }

  static List<Phrase> _blank(List<Phrase> phrases) => [
    for (final phrase in phrases) (start: phrase.start, end: phrase.end, text: ''),
  ];

  static bool _isReadable(List<Phrase> phrases) =>
      phrases.isNotEmpty && Phrases.isRussian(phrases.map((phrase) => phrase.text));

  // MARK: Ролик без субтитров

  Future<void> _listen() async {
    final ears = _tools.ears!;
    _isHearing = true;
    if (!ears.isReady()) _tools.notice('Докачиваю распознавание речи, ${_megabytes(ears.missing('en'))}, один раз');
    _show(DubStage.hearing);
    // Качаются вместе, чтобы не ждать дважды.
    final ready = ears.prepare(), sound = await ears.take(_video, isCancelled: () => !_isOn);
    if (!_isOn || sound == null) return;
    if (!await ready) return _refuse('распознавание не скачано', 'Распознавание речи не скачалось, звучит оригинал');
    final spoken = await ears.language(sound);
    if (!_isOn) return;
    if (spoken == null) return _refuse('речи не слышно', 'В ролике не слышно речи, звучит оригинал');
    _log.notice('[dub] $_id: язык $spoken');
    _tools.transcripts.hearLanguage(_id, spoken);
    if (spoken == 'ru') return _show(DubStage.native);
    if (ears.modelOf(spoken) == null) {
      return _refuse('такой язык не слышит: $spoken', 'Этот язык телефон не понимает, звучит оригинал');
    }
    if (!ears.isReady(spoken)) {
      _show(DubStage.fetching);
      final isHere = await ears.prepare(spoken);
      if (!isHere) return _refuse('распознавание не скачано', 'Распознавание речи не скачалось, звучит оригинал');
    }
    final language = await _interpret(spoken);
    if (language == null || !_isOn) return;
    _show(DubStage.hearing);

    _cast?.open();
    unawaited(_cast?.run(sound));
    final heard = <Cue>[], clock = Stopwatch()..start();
    Future<void>? speech;
    final isWhole = await ears.hear(_id, sound, spoken, (cues) {
      final next = Phrases.of(cues);
      if (!_isOn || next.isEmpty) return;
      heard.addAll(cues);
      _cast?.more(next);
      if (_translation case final translation?) {
        translation.more(next);
        _tools.words.more(_blank(next));
        unawaited(_tools.link.more(_id, _blank(next)));
      } else {
        // Сбой голоса узнаем ниже, когда дослушаем.
        speech = _speak(language, next, isGrowing: true)..ignore();
      }
    });
    if (!_isOn) return;
    _isHearing = false;
    if (!isWhole && heard.isEmpty) throw const FormatException('расслышать не вышло');
    if (heard.isEmpty) return _refuse('речи не слышно', 'В ролике не слышно речи, звучит оригинал');
    _log.notice('[dub] $_id: расслышал ${isWhole ? 'весь ролик' : 'часть'} за ${clock.elapsed.inSeconds} с');
    if (isWhole) _tools.transcripts.keepHeard(_id, spoken, heard);
    _cast?.close();
    _translation?.close();
    await speech;
  }
}
