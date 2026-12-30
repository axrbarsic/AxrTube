import 'dart:async';

import 'package:flutter/foundation.dart';

import '../cinema/cinema_file.dart';
import '../feed/video.dart';
import '../journal/journal.dart';
import '../player/player.dart';
import '../player/receiver.dart';
import '../youtube/player_info.dart';
import '../youtube/source_resolver.dart';
import 'tv_news.dart';
import 'tv_wish.dart';

/// Просьба телевизору и его ответ; `null` — не отозвался.
typedef TellTv = Future<Object?> Function(Map<String, Object?> order);

/// Плеер телефона, который умеет играть на телевизоре. Экраны разницы не видят: те же кнопки, полоса и очередь
/// становятся пультом.
class TvPlayer extends ChangeNotifier implements Player {
  TvPlayer(this._phone, {this.every = const Duration(seconds: 1)}) {
    _hearing = _phone.states.listen((state) {
      if (isOn) return;
      _last = state;
      _states.add(state);
    });
  }

  /// Столько вопросов подряд без ответа, и телевизор считается пропавшим.
  static const _patience = 6, _longest = Duration(seconds: 12);
  static const _log = AppLog('TV');

  final Player _phone;
  final Duration every;

  /// Без задержки: пока телевизора нет, прослойки как будто не существует.
  final _states = StreamController<PlayerState>.broadcast(sync: true);
  late final StreamSubscription<PlayerState> _hearing;

  /// Что сейчас на телефоне и что пойдёт следом. Задаёт приложение.
  Video? Function() current = () => null;
  List<Video> Function() upcoming = () => const [];

  /// Приложение не на экране: система разрывает связь, но телевизор в этом не виноват.
  bool Function() isAway = () => false;

  /// Телевизор показывает другой ролик: перешёл к нему сам или был занят им до нас. За ним пойдут `next`.
  void Function(Video video, List<Video> next)? onTurn;

  /// Пульт забрал другой телефон.
  void Function()? onTaken;

  /// Открывает телевизору файл с этого телефона и говорит, где его взять.
  Future<Map<String, Object?>> Function(String id, TellTv ask)? lendFilm;

  /// Записка о видео с сайта: файл с телефона для него не нужен.
  Future<Map<String, Object?>?> Function(String id)? webTicket;

  /// Боевой режим и вид заставки: телевизор открывает ролик сразу в них.
  Map<String, Object?> Function() mode = () => const {};

  /// Имя этого телефона для телевизора: случайное, живёт, пока стоит приложение.
  String hand = '';

  PlayerState _last = const PlayerState();
  TellTv? _tell;
  Timer? _timer;
  TvNews _news = const TvNews();
  final _since = Stopwatch();
  ReceiverStage _stage = ReceiverStage.connecting;
  final _wish = TvWish();
  int _misses = 0, _orders = 0, _beats = 0;
  bool _isAsking = false;

  /// Человек только что нажал AXR: пульт наш, даже если телевизор ещё слушается другого.
  bool _claims = false;

  /// Язык звука, выбранный на телефоне: телевизор говорит на нём же.
  String? _sound;

  /// Играет не телефон, а телевизор.
  bool get isOn => _tell != null;

  /// Что телевизор показывает на самом деле и в каком режиме.
  Video? get shown => _stage == ReceiverStage.playing ? _news.video : null;
  Map<String, Object?>? get shownMode => _news.mode;

  /// Просьба, у которой нет своей кнопки в плеере.
  Future<void> ask(Map<String, Object?> order) => _order(order);

  /// То, что телевизору полезно знать: на пульт это не влияет.
  Future<Object?> whisper(Map<String, Object?> order) async => _tell?.call(order);

  /// Для телевизора искать поток на телефоне незачем: он спросит YouTube сам, и вопрос будет один.
  PlayableSource sourceOf(String videoId) {
    final video = current();
    return PlayableSource(
      info: PlayerInfo(
        videoId: videoId,
        title: video?.title ?? '',
        channel: video?.channel ?? '',
        duration: video?.duration ?? Duration.zero,
        isLive: video?.isLive ?? false,
        hls: null,
        formats: const [],
      ),
      url: Uri.parse('file:///tv/$videoId'),
      agent: '',
      isHls: true,
    );
  }

  /// `true` — подхватили то, что на телевизоре уже идёт ([picksUp]). Иначе свой ролик надо открыть заново:
  /// он пойдёт на телевизор. [showsOwn]: он вот-вот откроется, чужое подхватывать незачем.
  Future<bool> connect(TellTv send, {bool picksUp = false, bool showsOwn = false}) async {
    // `await` здесь нужен: у ответа бывает свой, более узкий вид, и срок ожидания на нём ломается.
    Future<Object?> tell(Map<String, Object?> order) async => await send({...order, 'hand': hand});

    _log.notice('[tv] выбран телевизор с AxrTube');
    _tell = tell;
    _wish.forget();
    _claims = true;
    _misses = 0;
    _stage = ReceiverStage.connecting;
    final video = current(), isOwn = video != null && _last.videoId == video.id;
    _news = isOwn ? TvNews(video: video, position: _last.position, duration: _last.duration) : const TvNews();
    // Место экраны получают дважды в секунду, а телевизор спрашиваем вдвое реже.
    _timer = Timer.periodic(every ~/ 2, (_) {
      _report();
      if ((_beats++).isOdd) unawaited(_look());
    });
    _report();
    notifyListeners();
    await _phone.stop();
    if (picksUp || video == null && !showsOwn) await _order({'do': 'take'});
    final hasPicked = _stage == ReceiverStage.playing && _news.video != null && !_news.isEnded;
    // Экраны должны узнать о телевизоре раньше, чем ролик откроют заново.
    await Future<void>.delayed(Duration.zero);
    return hasPicked;
  }

  /// Без [stops] телевизор показывает своё дальше.
  Future<void> disconnect({bool stops = true}) async {
    final tell = _tell, last = _news.toState(_stage, since: _passed);
    if (tell == null) return;
    _log.notice('[tv] возвращаю на телефон с ${last.position.inSeconds} с');
    _tell = null;
    _timer?.cancel();
    _states.add(PlayerState(videoId: last.videoId, position: last.position, duration: last.duration));
    notifyListeners();
    // Выключенный телевизор не должен задерживать телефон.
    if (stops) unawaited(tell({'do': 'stop'}));
    await Future<void>.delayed(Duration.zero);
  }

  /// Телевизор не трогаем и ролик у себя не продолжаем: его ведёт другой телефон.
  void _letGo() {
    _log.notice('[tv] пульт у другого телефона');
    _tell = null;
    _timer?.cancel();
    onTaken?.call();
    _states.add(const PlayerState());
    notifyListeners();
  }

  /// Связь вернулась: узнаём, что на телевизоре, не дожидаясь своей очереди.
  void wakeUp() {
    if (!isOn) return;
    _misses = 0;
    unawaited(_look());
  }

  Duration get _passed => _stage == ReceiverStage.playing ? _since.elapsed : Duration.zero;

  Future<void> _look() async {
    if (_isAsking || !isOn) return;
    _isAsking = true;
    final before = _orders;
    Object? answer;
    try {
      // Связь бывает рвётся на полуслове: без срока экран застыл бы на старом ответе навсегда.
      answer = await _tell?.call({'do': 'look'}).timeout(_longest, onTimeout: () => null);
    } on Exception catch (error) {
      _log.notice('[tv] вопрос не ушёл: $error');
    } finally {
      _isAsking = false;
    }
    // Пока ждали, ушла новая просьба: этот ответ уже о прошлом.
    if (before == _orders) _heard(answer);
  }

  Future<void> _order(Map<String, Object?> order) async {
    final tell = _tell, round = ++_orders;
    final answer = await tell?.call(order);
    if (round != _orders || tell != _tell) return;
    _heard(answer);
  }

  void _heard(Object? answer) {
    if (!isOn) return;
    final whose = answer is Map ? answer['whose'] : null;
    if (whose == 'other' && !_claims) return _letGo();
    if (whose == 'mine') _claims = false;
    final news = whose == 'other' ? null : TvNews.read(answer);
    if (news == null) {
      if (isAway()) return;
      if (++_misses < _patience || _stage == ReceiverStage.failed) return;
      _log.notice('[tv] телевизор не отвечает');
      _stage = ReceiverStage.failed;
      _news = TvNews(video: _news.video, position: _news.position, duration: _news.duration);
      return _report();
    }
    if (_stage != ReceiverStage.playing) _log.notice('[tv] телевизор отвечает');
    _misses = 0;
    _stage = ReceiverStage.playing;
    // Ролик закрыли с пульта: место помним, чтобы продолжить с него.
    _news = news.video == null
        ? TvNews(position: _news.position, duration: _news.duration, isLoading: news.isLoading)
        : _wish.over(news);
    _since
      ..reset()
      ..start();
    _report();
    if (news.video case final video? when video.id != current()?.id) {
      final next = (answer as Map)['next'];
      onTurn?.call(video, [
        for (final one in next is List ? next : const <Object?>[])
          if (one case final Map<String, Object?> map when map['id'] is String) Video.fromMap(map),
      ]);
    }
  }

  void _report() {
    if (isOn) _states.add(_news.toState(_stage, since: _passed));
  }

  // MARK: Плеер

  @override
  Stream<PlayerState> get states => _states.stream;
  @override
  Stream<List<double>> get scope => _phone.scope;
  @override
  Stream<bool> get turns => _phone.turns;

  @override
  Future<void> open(PlayableSource source, {Duration start = Duration.zero, bool hasCover = true}) async {
    if (!isOn) return _phone.open(source, start: start, hasCover: hasCover);
    // Телевизор перешёл к этому ролику сам, телефон его только догоняет.
    final isThere = _news.video?.id == source.info.videoId && _news.problem == null && !_news.isEnded;
    if (isThere && _stage == ReceiverStage.playing) return _report();
    await _send(source.info.videoId, start);
  }

  Future<void> _send(String videoId, Duration start) async {
    _wish.forget();
    final tell = _tell, web = await webTicket?.call(videoId);
    final film = web ?? (isCinema(videoId) && tell != null ? await lendFilm?.call(videoId, tell) : null);
    final video = current();
    if (film != null && video?.id != videoId) return;
    return _order({
      'do': film == null ? 'open' : 'film',
      'film': ?film,
      if (_claims) 'claims': true,
      'mode': mode(),
      'video': video != null && video.id == videoId ? video.toMap() : {'id': videoId},
      'at': start.inMilliseconds,
      'language': _sound,
      'next': [for (final one in upcoming().take(50)) one.toMap()],
    });
  }

  @override
  Future<void> toggle() async {
    if (!isOn) return _phone.toggle();
    // На телевизоре ролик закрыли с пульта или он кончился: начинаем заново.
    if (current() case final video? when _news.video == null || _news.isEnded) {
      return _send(video.id, _news.isEnded ? Duration.zero : _news.position);
    }
    final plays = !_news.isPlaying;
    _wish.play(isOn: plays);
    _pretend(_news.change(isPlaying: plays, position: _news.position + (plays ? Duration.zero : _passed)));
    await _order({'do': plays ? 'play' : 'pause'});
  }

  @override
  Future<void> stop() async => isOn ? await _order({'do': 'stop'}) : await _phone.stop();

  @override
  Future<void> seek(Duration position) async {
    if (!isOn) return _phone.seek(position);
    if (_news.video != null) {
      _wish.seek(position);
      _pretend(_news.change(position: position));
    }
    await _order({'do': 'seek', 'to': position.inMilliseconds});
  }

  /// Показываем просьбу исполненной, не дожидаясь ответа.
  void _pretend(TvNews news) {
    _news = news;
    _since
      ..reset()
      ..start();
    _report();
  }

  @override
  Future<void> setSpeed(double speed) async =>
      isOn ? await _order({'do': 'speed', 'speed': speed}) : await _phone.setSpeed(speed);

  @override
  Future<void> setQuality(int? height) async => isOn ? null : await _phone.setQuality(height);
  @override
  Future<void> setSound(String? language) async {
    if (language != null && language.startsWith('#')) {
      return isOn ? _order({'do': 'sound', 'language': language}) : _phone.setSound(language);
    }
    final isNew = language != _sound;
    _sound = language;
    if (!isOn) return _phone.setSound(language);
    if (isNew) await _order({'do': 'sound', 'language': language});
  }

  /// Телевизор субтитров из файла пока не показывает.
  @override
  Future<void> setWords(String? track) async => isOn ? null : await _phone.setWords(track);

  @override
  Future<void> retryReceiver() async {
    if (!isOn) return _phone.retryReceiver();
    _claims = true;
    _misses = 0;
    _stage = ReceiverStage.connecting;
    _report();
    if (current() case final video?) await _send(video.id, _news.position);
  }

  @override
  Future<bool> chooseReceiver() => _phone.chooseReceiver();

  @override
  void dispose() {
    // Ответ телевизора ещё может прийти: слушать его уже некому.
    _tell = null;
    _timer?.cancel();
    unawaited(_hearing.cancel());
    unawaited(_states.close());
    super.dispose();
  }
}
