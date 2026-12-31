import 'dart:async';

import 'package:flutter/foundation.dart';

import '../journal/journal.dart';
import '../player/playback.dart';
import '../settings/settings.dart';
import '../transcript/transcripts.dart';
import 'dub_link.dart';
import 'phrases.dart';
import 'voice_pack.dart';

enum DubStage {
  /// Голос сейчас не нужен.
  idle,
  preparing,
  speaking,

  /// Русского текста у ролика нет.
  noText,

  /// Ролик и так на русском.
  native,

  /// Телефон не успевает за роликом.
  slow,
  failed,
}

/// Русский голос поверх ролика: берёт русскую стенограмму и отдаёт её голосу, пока ролик играет на телефоне.
class Dub extends ChangeNotifier {
  Dub(this._playback, this._transcripts, this._settings, this._link, this.pack, {required this._onNotice}) {
    _link.onNews = _heard;
    _renewed = _transcripts.renewed.listen((id) {
      if (id == _id && stage == DubStage.noText) _restart();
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
  late final StreamSubscription<String> _renewed;
  late final List<Listenable> _sources = [_playback, _playback.state, _settings, pack];
  static const _log = AppLog('Dub');

  DubStage stage = DubStage.idle;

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

  Future<void> look() async => _changed();

  void _changed() {
    final id = _wanted;
    if (id != _id || id != null && _speaker != _settings.voice) return _restart();
    // Дорожки ролика узнаём, только когда он уже заиграл.
    if (id != null && stage != DubStage.native && _hasRussianSound) {
      unawaited(_link.stop());
      _show(DubStage.native);
    }
  }

  void _restart() {
    _id = _wanted;
    _speaker = _settings.voice;
    final attempt = ++_attempt;
    unawaited(_link.stop());
    _show(_id == null ? DubStage.idle : DubStage.preparing);
    if (_id case final id?) unawaited(_begin(id, attempt));
  }

  bool get _hasRussianSound => _playback.state.value.sounds.any(
    (track) => track.isSelected && track.language.startsWith('ru') && _playback.state.value.sounds.length > 1,
  );

  /// Ролик снят на русском: его распознал сам YouTube, а если дорожек не видно — по названию.
  bool _isNative(String id) {
    if (_hasRussianSound) return true;
    if (_forced == id) return false;
    final tracks = _playback.source?.info.captions ?? const [];
    if (tracks.isEmpty) return Phrases.isRussian([_playback.current?.title ?? '']);
    final heard = tracks.where((track) => track.isRecognized);
    return heard.isNotEmpty ? heard.any((track) => track.isRussian) : tracks.every((track) => track.isRussian);
  }

  Future<void> _begin(String id, int attempt) async {
    if (_isNative(id)) return _show(DubStage.native);
    _isTold = false;
    try {
      var phrases = Phrases.of(await _transcripts.of(id));
      if (!_isReadable(phrases)) {
        // iPhone переводит текст сам, и первые секунды тот ещё на языке ролика.
        await _transcripts.settled(id);
        phrases = Phrases.of(await _transcripts.of(id));
      }
      if (attempt != _attempt) return;
      if (!_isReadable(phrases)) {
        _onNotice('Русского текста у ролика пока нет, звучит оригинал');
        return _show(DubStage.noText);
      }
      if (!await _link.start(id, pack.path, _speaker, phrases) && attempt == _attempt) _show(DubStage.failed);
    } on Exception catch (error) {
      if (attempt != _attempt) return;
      _log.notice('$id: текста нет: $error');
      _onNotice('Русского текста у ролика нет, звучит оригинал');
      _show(DubStage.noText);
    }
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
    notifyListeners();
  }

  @override
  void dispose() {
    for (final source in _sources) {
      source.removeListener(_changed);
    }
    unawaited(_renewed.cancel());
    super.dispose();
  }
}
