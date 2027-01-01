import 'dart:async';

import 'package:flutter/foundation.dart';

import '../crowd/crowd.dart';
import '../journal/journal.dart';
import '../player/playback.dart';
import '../player/receiver.dart';
import '../settings/settings.dart';
import '../stress/stress.dart';
import '../transcript/transcripts.dart';
import 'dub_cast.dart';
import 'dub_link.dart';
import 'dub_words.dart';
import 'dub_work.dart';
import 'ears.dart';
import 'interpreter.dart';
import 'phrases.dart';
import 'voice_pack.dart';
import 'voice_post.dart';

export 'dub_work.dart' show DubStage;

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
    this.ears,
    this.stress,
    this.crowd,
    this._tellTv,
    this._canTvTalk,
  }) {
    _link
      ..onNews = _heard
      ..onPiece = (id, piece) => _post?.add(id, piece);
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

  /// Слух: без него ролик без субтитров остаётся без голоса.
  final Ears? ears;

  /// Различает людей, чтобы у каждого был свой голос.
  final Crowd? crowd;

  /// Ударения: расставляет их сам голос, а здесь только закачка.
  final Stress? stress;

  /// Дорога к телевизору и умеет ли он говорить нашим голосом.
  final Future<Object?> Function(Map<String, Object?> order)? _tellTv;
  final bool Function()? _canTvTalk;
  late final _post = switch (_tellTv) {
    final tell? => VoicePost(tell, place: () => _playback.state.value.position, onLost: _again),
    null => null,
  };
  Timer? _waiting;

  /// Голос готовится для телевизора.
  bool _isAway = false;
  DubWork? _work;
  late final _tools = DubTools(
    transcripts: _transcripts,
    link: _link,
    words: words,
    place: () => _playback.state.value.position,
    show: _show,
    notice: _onNotice,
    isNative: _isNative,
    interpreter: interpreter,
    ears: ears,
    cast: (id) => _isMany ? DubCast(id, crowd!, _link, _speaker) : null,
  );
  late final StreamSubscription<String> _renewed;
  late final List<Listenable> _sources = [_playback, _playback.state, _settings, pack, ?crowd];
  static const _log = AppLog('Dub');

  DubStage stage = DubStage.idle;

  /// Голос звучит прямо сейчас, а не ждёт следующей фразы.
  final talks = ValueNotifier(false);

  /// Что и когда говорит голос: стенограмма идёт за ним.
  final words = DubWords();

  /// На сколько вперёд готов голос.
  Duration _supply = Duration.zero;
  bool _isShort = false;

  /// Голос ролика готовится прямо сейчас: другой тяжёлой работе лучше подождать.
  bool get isHungry => switch (stage) {
    DubStage.fetching || DubStage.hearing || DubStage.preparing => _playback.state.value.isPlaying,
    DubStage.speaking || DubStage.slow => _supply < const Duration(seconds: 40),
    _ => false,
  };

  /// Голос ролика ещё может понадобиться.
  bool get isAtWork => isHungry || stage == DubStage.speaking || stage == DubStage.slow;

  /// Для какого ролика и каким голосом уже начали.
  String? _id;
  int _speaker = 0;
  bool _isMany = false;
  bool get _mayBeMany => _settings.manyVoices && (crowd?.isFit ?? false);
  bool _isTold = false;

  /// Человек включил голос именно на этом ролике: догадке о русском языке не верим.
  String? _forced;

  void turn({required bool isOn}) {
    _forced = isOn ? _playback.current?.id : null;
    _settings.russianVoice = isOn;
  }

  /// Скачивает всё нужное заранее: голос, перевод с английского и распознавание английской речи.
  Future<void> fetch() async {
    await pack.fetch();
    if (pack.isReady) await _prepare();
  }

  Future<void> _prepare() async {
    if (!(interpreter?.isReady('en') ?? true)) await interpreter?.prepare('en');
    if (!(ears?.isReady('en') ?? true)) await ears?.prepare('en');
    if (!(stress?.isReady ?? true)) await stress?.prepare();
  }

  /// Сколько всего скачивать, байты.
  int get size =>
      pack.missing + (interpreter?.missing('en') ?? 0) + (ears?.missing('en') ?? 0) + (stress?.missing ?? 0);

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
        _isReachable(now.receiver) &&
        now.videoId == video.id;
    return isFit ? video.id : null;
  }

  /// По AirPlay звучит сам телевизор, и наш голос туда не попал бы. А в AxrTube на телевизоре его можно отправить.
  /// Связь ненадолго пропала — начатое не бросаем.
  bool _isReachable(Receiver? receiver) =>
      receiver == null || receiver.isApp && _post != null && (_isAway && _id != null || (_canTvTalk?.call() ?? false));

  bool get _isOnTv => _playback.state.value.receiver?.isApp ?? false;

  /// Телевизор забыл наш голос. Не сразу: он может ещё только открывать ролик.
  void _again() {
    _waiting?.cancel();
    _waiting = Timer(const Duration(seconds: 3), () {
      if (_isAway && _id != null) _restart();
    });
  }

  void _tellPlace() {
    final now = _playback.state.value;
    if (_isAway && _id != null) unawaited(_link.place(_id!, now.position, isPlaying: now.isPlaying && !now.isLoading));
  }

  /// Начинает работу. Переводчик качает заранее, на безлимитной сети: посреди ролика его пришлось бы ждать.
  Future<void> look({Future<bool> Function()? isUnmetered}) async {
    _changed();
    final isWhole = (interpreter?.isReady('en') ?? true) && (ears?.isReady('en') ?? true) && (stress?.isReady ?? true);
    if (!_settings.russianVoice || !pack.isReady || isWhole) return;
    if (await isUnmetered?.call() ?? false) await _prepare();
  }

  void _changed() {
    final id = _wanted;
    if (id != _id || id != null && (_speaker != _settings.voice || _isAway != _isOnTv || _isMany != _mayBeMany)) {
      return _restart();
    }
    _tellPlace();
    // Дорожки ролика узнаём, только когда он уже заиграл.
    if (id != null && stage != DubStage.native && _hasRussianSound) {
      _hush();
      _show(DubStage.native);
    }
  }

  void _restart() {
    _id = _wanted;
    _speaker = _settings.voice;
    _isMany = _mayBeMany;
    _isAway = _isOnTv;
    _hush();
    _show(_id == null ? DubStage.idle : DubStage.preparing);
    if (_id == null) return;
    _isTold = false;
    _supply = Duration.zero;
    if (_isAway) _post?.begin(_id!);
    final work = _work = DubWork(_playback.current!, _tools, folder: pack.path, speaker: _speaker, isAway: _isAway);
    unawaited(work.run());
  }

  void _hush() {
    talks.value = false;
    words.clear();
    _work?.stop();
    _work = null;
    _waiting?.cancel();
    _post?.stop();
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

  void _heard(DubNews news) {
    if (news.id != _id || stage == DubStage.native) return;
    if (news.error case final error?) {
      _log.error('${news.id}: голос не работает: $error');
      _onNotice('Русский голос не запустился, звучит оригинал');
      return _show(DubStage.failed);
    }
    talks.value = news.talks;
    _supply = news.supply;
    words.plan(news.plan, _playback.state.value.position);
    if (news.ratio == 0) return;
    _watchSupply(news.id);
    if (!_isTold) {
      _isTold = true;
      _log.notice('[dub] ${news.id}: голос быстрее речи в ${news.ratio.toStringAsFixed(1)} раза');
    }
    final isSlow = news.ratio < 1 && news.supply < const Duration(seconds: 2);
    if (isSlow && stage != DubStage.slow) _log.notice('[dub] ${news.id}: не успевает, ${news.ratio}');
    _show(isSlow ? DubStage.slow : DubStage.speaking);
  }

  /// Запас для телевизора кончается: в журнале видно, голос не успевает или дорога.
  void _watchSupply(String id) {
    final isShort = _isAway && _playback.state.value.isPlaying && _supply < const Duration(seconds: 8);
    if (isShort && !_isShort) _log.notice('[dub] $id: запас ${_supply.inSeconds} с, не ушло фраз ${_post?.waiting}');
    _isShort = isShort || _isShort && _supply < const Duration(seconds: 20);
  }

  void _show(DubStage now) {
    if (now == stage) return;
    stage = now;
    if (_id case final id?) _log.notice('[dub] $id: ${now.name}');
    notifyListeners();
  }

  @override
  void dispose() {
    _work?.stop();
    _waiting?.cancel();
    _post?.stop();
    for (final source in _sources) {
      source.removeListener(_changed);
    }
    unawaited(_renewed.cancel());
    talks.dispose();
    words.dispose();
    super.dispose();
  }
}
