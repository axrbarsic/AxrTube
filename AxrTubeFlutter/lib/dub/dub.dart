import 'dart:async';

import 'package:flutter/foundation.dart';

import '../journal/journal.dart';
import '../player/playback.dart';
import '../settings/settings.dart';
import '../transcript/transcripts.dart';
import '../transcript/web_vtt.dart';
import 'dub_link.dart';
import 'dub_words.dart';
import 'interpreter.dart';
import 'live_translation.dart';
import 'phrases.dart';
import 'voice_pack.dart';

enum DubStage {
  /// Голос сейчас не нужен.
  idle,
  preparing,

  /// Докачивает переводчик.
  fetching,
  speaking,

  /// Субтитров нет или перевести их не вышло.
  noText,

  /// Ролик и так на русском.
  native,

  /// Телефон не успевает за роликом.
  slow,
  failed,
}

/// Русский голос поверх ролика: берёт русскую стенограмму и отдаёт её голосу, пока ролик играет на телефоне.
class Dub extends ChangeNotifier {
  Dub(
    this._playback,
    this._transcripts,
    this._settings,
    this._link,
    this.pack, {
    required this._onNotice,
    this.interpreter,
  }) {
    _link.onNews = _heard;
    _renewed = _transcripts.renewed.listen((id) {
      // Система перевела раньше, чем скачался свой переводчик, — говорим, не дожидаясь.
      if (id == _id && (stage == DubStage.noText || stage == DubStage.fetching)) _restart();
    });
    for (final source in _sources) {
      source.addListener(_changed);
    }
  }

  final Playback _playback;
  final Transcripts _transcripts;
  final Settings _settings;
  final DubLink _link;
  final VoicePack pack;
  final void Function(String text) _onNotice;

  /// Переводчик на телефоне. Без него ждём перевода от системы или YouTube.
  final Interpreter? interpreter;
  LiveTranslation? _translation;
  late final StreamSubscription<String> _renewed;
  late final List<Listenable> _sources = [_playback, _playback.state, _settings, pack];
  static const _log = AppLog('Dub');

  DubStage stage = DubStage.idle;

  /// Голос звучит прямо сейчас, а не ждёт следующей фразы.
  final talks = ValueNotifier(false);

  /// Что и когда говорит голос: стенограмма идёт за ним.
  final words = DubWords();

  /// Для какого ролика и каким голосом уже начали.
  String? _id;
  int _speaker = 0, _attempt = 0;
  bool _isTold = false;

  /// Человек включил голос именно на этом ролике: догадке о русском языке не верим.
  String? _forced;

  void turn({required bool isOn}) {
    _forced = isOn ? _playback.current?.id : null;
    _settings.russianVoice = isOn;
  }

  /// Скачивает всё нужное заранее: голос и перевод с английского.
  Future<void> fetch() async {
    await pack.fetch();
    if (pack.isReady) await interpreter?.prepare('en');
  }

  /// Сколько всего скачивать, байты.
  int get size => pack.missing + (interpreter?.missing('en') ?? 0);

  /// Ролик, которому голос нужен прямо сейчас.
  String? get _wanted {
    final video = _playback.current, now = _playback.state.value;
    final isFit =
        _settings.russianVoice &&
        pack.isReady &&
        video != null &&
        !_playback.isShort &&
        !_playback.isFilm &&
        !_playback.isOpening &&
        _playback.source?.info.isLive != true &&
        // На телевизоре звучит он сам, голос телефона туда не попал бы.
        now.receiver == null &&
        now.videoId == video.id;
    return isFit ? video.id : null;
  }

  /// Начинает работу. Переводчик качает заранее, на безлимитной сети: посреди ролика его пришлось бы ждать.
  Future<void> look({Future<bool> Function()? isUnmetered}) async {
    _changed();
    if (!_settings.russianVoice || !pack.isReady || (interpreter?.isReady('en') ?? true)) return;
    if (await isUnmetered?.call() ?? false) await interpreter?.prepare('en');
  }

  void _changed() {
    final id = _wanted;
    if (id != _id || id != null && _speaker != _settings.voice) return _restart();
    // Дорожки ролика узнаём, только когда он уже заиграл.
    if (id != null && stage != DubStage.native && _hasRussianSound) {
      _hush();
      _show(DubStage.native);
    }
  }

  void _restart() {
    _id = _wanted;
    _speaker = _settings.voice;
    final attempt = ++_attempt;
    _hush();
    _show(_id == null ? DubStage.idle : DubStage.preparing);
    if (_id case final id?) unawaited(_begin(id, attempt));
  }

  void _hush() {
    talks.value = false;
    words.clear();
    if (_translation case final old?) {
      old.stop();
      _translation = null;
      unawaited(interpreter?.rest());
    }
    unawaited(_link.stop());
  }

  bool get _hasRussianSound => _playback.state.value.sounds.any(
    (track) => track.isSelected && track.language.startsWith('ru') && _playback.state.value.sounds.length > 1,
  );

  /// Ролик снят на русском: его распознал сам YouTube, а если дорожек не видно — по имени канала.
  /// Названию верить нельзя: чужие YouTube переводит на русский.
  bool _isNative(String id) {
    if (_hasRussianSound) return true;
    if (_forced == id) return false;
    final tracks = _playback.source?.info.captions ?? const [];
    if (tracks.isEmpty) {
      final spoken = _transcripts.spokenIn(id);
      return spoken?.startsWith('ru') ?? Phrases.isRussian([_playback.current?.channel ?? '']);
    }
    final heard = tracks.where((track) => track.isRecognized);
    return heard.isNotEmpty ? heard.any((track) => track.isRussian) : tracks.every((track) => track.isRussian);
  }

  Future<void> _begin(String id, int attempt) async {
    if (_isNative(id)) return _show(DubStage.native);
    _isTold = false;
    try {
      var phrases = Phrases.of(await _transcripts.of(id));
      if (!_isReadable(phrases) && interpreter == null) {
        await _transcripts.settled(id);
        phrases = Phrases.of(await _transcripts.of(id));
      }
      if (attempt != _attempt) return;
      if (_isNative(id)) return _show(DubStage.native);
      if (!_isReadable(phrases)) return await _translateAlong(id, attempt, phrases);
      words.begin(id, phrases);
      if (!await _link.start(id, pack.path, _speaker, phrases) && attempt == _attempt) {
        _log.error('[dub] $id: плеер не готов');
        _show(DubStage.failed);
      }
    } on Exception catch (error) {
      if (attempt != _attempt) return;
      _refuse('$id: $error', 'Не вышло перевести этот ролик, звучит оригинал');
    }
  }

  void _refuse(String reason, String notice) {
    _hush();
    _log.notice('[dub] $reason');
    _onNotice(notice);
    _show(DubStage.noText);
  }

  /// Голос начинает сразу, а перевод подаётся ему по ходу ролика.
  Future<void> _translateAlong(String id, int attempt, List<Phrase> phrases) async {
    final interpreter = this.interpreter, told = _transcripts.languageOf(id) ?? _transcripts.spokenIn(id) ?? 'en';
    final language = interpreter?.known(told);
    if (interpreter == null || language == null || phrases.isEmpty) {
      return _refuse(
        '$id: нечем перевести, язык $told, фраз ${phrases.length}',
        'Перевода у ролика нет, звучит оригинал',
      );
    }
    if (!interpreter.isReady(language)) {
      _show(DubStage.fetching);
      _onNotice('Докачиваю переводчик, ${(interpreter.missing(language) / 1000000).ceil()} МБ, один раз');
      final isHere = await interpreter.prepare(language);
      if (attempt != _attempt) return;
      if (!isHere) return _refuse('$id: переводчик не скачан', 'Переводчик не скачался, звучит оригинал');
    }
    _show(DubStage.preparing);
    final blank = [for (final phrase in phrases) (start: phrase.start, end: phrase.end, text: '')];
    words.begin(id, blank);
    if (!await _link.start(id, pack.path, _speaker, blank)) throw const FormatException('плеер не готов');
    if (attempt != _attempt) return;
    final translation = _translation = LiveTranslation(
      phrases,
      translate: (texts) => interpreter.translate(language, texts),
      place: () => _playback.state.value.position,
      give: (fresh) {
        unawaited(_link.add(id, fresh));
        words.tell(fresh, _playback.state.value.position);
      },
    );
    final whole = await translation.run();
    if (whole == null) return;
    words.show();
    unawaited(interpreter.rest());
    _log.notice('[dub] $id: переведён целиком, фраз ${whole.length}');
    _transcripts.keepRussian(id, [for (final one in whole) Cue(start: one.start, end: one.end, text: one.text)]);
  }

  static bool _isReadable(List<Phrase> phrases) =>
      phrases.isNotEmpty && Phrases.isRussian(phrases.map((phrase) => phrase.text));

  void _heard(DubNews news) {
    if (news.id != _id || stage == DubStage.native) return;
    if (news.error case final error?) {
      _log.error('${news.id}: голос не работает: $error');
      _onNotice('Русский голос не запустился, звучит оригинал');
      return _show(DubStage.failed);
    }
    talks.value = news.talks;
    words.plan(news.plan, _playback.state.value.position);
    if (news.ratio == 0) return;
    if (!_isTold) {
      _isTold = true;
      _log.notice('[dub] ${news.id}: голос быстрее речи в ${news.ratio.toStringAsFixed(1)} раза');
    }
    final isSlow = news.ratio < 1 && news.supply < const Duration(seconds: 2);
    if (isSlow && stage != DubStage.slow) _log.notice('[dub] ${news.id}: не успевает, ${news.ratio}');
    _show(isSlow ? DubStage.slow : DubStage.speaking);
  }

  void _show(DubStage now) {
    if (now == stage) return;
    stage = now;
    if (_id case final id?) _log.notice('[dub] $id: ${now.name}');
    notifyListeners();
  }

  @override
  void dispose() {
    _translation?.stop();
    for (final source in _sources) {
      source.removeListener(_changed);
    }
    unawaited(_renewed.cancel());
    talks.dispose();
    words.dispose();
    super.dispose();
  }
}
