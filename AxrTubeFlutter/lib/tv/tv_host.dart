import 'dart:async';

import '../cinema/cinema.dart';
import '../feed/video.dart';
import '../journal/journal.dart';
import '../player/playback.dart';
import '../settings/settings.dart';
import 'tv_effects.dart';
import 'tv_mode.dart';
import 'tv_news.dart';
import 'tv_voice.dart';
import 'tv_words.dart';

/// Приложение на телевизоре: исполняет просьбы телефона и рассказывает, что на экране.
/// Ролик дальше играет сам, телефон может уснуть.
class TvHost {
  TvHost(this._playback, {this._comeForward, this._cinema});

  static const _log = AppLog('TV');

  final Playback _playback;

  /// Фильмы с телефона.
  final Cinema? _cinema;

  /// На телевизоре могла включиться заставка.
  final Future<void> Function()? _comeForward;

  /// Столько телевизор включает ролик за роликом сам, если ни телефон, ни пульт о себе не напомнили.
  static const _trust = Duration(hours: 2);

  /// Телефон, у которого сейчас пульт. Он один: последний, на котором нажали AXR.
  String? _holder;

  /// Русский голос, который готовит телефон; `null` — здесь его нет.
  TvVoice? voice;

  /// Текст, который прислал телефон.
  final words = TvWords();
  final _silence = Stopwatch()..start();

  /// Телефон с пультом недавно спрашивал, что на экране.
  bool get isPhoneHere => _silence.elapsed < const Duration(seconds: 30);

  /// Ролики остановились, потому что ими давно никто не управлял.
  bool hasStopped = false;

  /// Человек рядом: с пультом телевизора или с телефоном.
  void touch() {
    hasStopped = false;
    _silence.reset();
  }

  bool mayGoOn() {
    hasStopped = _silence.elapsed > _trust;
    if (hasStopped) _log.notice('[tv] давно никто не управлял, следующий ролик не включаю');
    return !hasStopped;
  }

  /// `null` — просьба непонятна.
  Future<Object?> obey(Object? order) async {
    if (order is! Map<String, Object?>) return null;
    final hand = order['hand'] as String? ?? '', what = order['do'];
    if (what == 'pulse') return {'pulse': await pulse()};
    if (what != 'look') {
      // Прежние версии приложения пульт не просят, а сразу присылают ролик.
      if (what == 'take' ||
          (what == 'open' || what == 'film' || what == 'net' || what == 'door') &&
              (order['claims'] == true || hand.isEmpty)) {
        if (_holder != hand) _log.notice('[tv] пульт взял ${_holder == null ? '' : 'другой '}телефон');
        _holder = hand;
      }
      if ((_holder ??= hand) != hand) return _answer(hand);
    }
    if (_holder == hand) touch();
    // Дверь у каждого фильма новая: прежний при этом закрывается, поэтому просьба идёт вместе с самим фильмом.
    if (what == 'door') return {..._answer(hand), 'door': await _cinema?.openDoor()};
    if (what == 'voice') return {..._answer(hand), 'voice': await voice?.take(order)};
    if (!await _do(order)) return null;
    if (what == 'stop') _holder = null;
    return {
      ..._answer(hand),
      if (what == 'net') ...{'net': _cinema?.net, 'netProblem': _cinema?.netProblem},
      if (what == 'take') 'next': [for (final one in _upcoming.take(50)) one.toMap()],
    };
  }

  Map<String, Object?> _answer(String hand) => {
    ...news.toMap(),
    if (_playback.current == null) 'last': ?last(),
    'whose': _holder == null
        ? 'none'
        : _holder == hand
        ? 'mine'
        : 'other',
  };

  Iterable<Video> get _upcoming => switch (_playback.queue.place) {
    final now? => _playback.queue.videos.skip(now + 1),
    _ => const [],
  };

  Future<bool> _do(Map<String, Object?> order) async {
    switch (order) {
      case {'do': 'look' || 'take'}:
        break;
      case {
            'do': 'open',
            'video': final Map<String, Object?> video,
            'at': final int at,
            'next': final List<Object?> next,
          }
          when video['id'] is String:
        _follow(order['mode']);
        _speak(order['language']);
        _cinema?.closeNet();
        _open(Video.fromMap(video), Duration(milliseconds: at), [
          for (final one in next)
            if (one case final Map<String, Object?> map when map['id'] is String) Video.fromMap(map),
        ]);
      case {'do': 'net'}:
        if (_cinema case final cinema?) unawaited(cinema.openNet(isFresh: order['fresh'] == true));
      case {'do': 'film', 'video': final Map<String, Object?> video, 'at': final int at, 'film': final Object film}
          when video['id'] is String:
        final isOurs = await _cinema?.accept(video['id']! as String, film) ?? false;
        if (!isOurs) return false;
        _follow(order['mode']);
        // Раздачу телевизор качает сам, поэтому и следующие серии включит без телефона.
        final next = order['next'], isOwn = _cinema?.isStream(video['id']! as String) ?? false;
        _open(Video.fromMap(video), Duration(milliseconds: at), [
          for (final one in isOwn && next is List ? next : const <Object?>[])
            if (one case final Map<String, Object?> map when _cinema!.isStream('${map['id']}')) Video.fromMap(map),
        ]);
      case {'do': 'play'}:
        await _comeForward?.call();
        if (_playback.problem != null) {
          unawaited(_playback.retry());
        } else if (!news.isPlaying && !news.isLoading) {
          await _playback.toggle();
        }
      case {'do': 'pause'}:
        await _playback.pause();
      case {'do': 'seek', 'to': final int to}:
        await _playback.player.seek(Duration(milliseconds: to));
      case {'do': 'speed', 'speed': final num speed}:
        await _playback.player.setSpeed(speed.toDouble());
      case {'do': 'sound'}:
        _speak(order['language']);
      case {'do': 'mode'}:
        _follow(order);
      case {'do': 'words', 'id': final String id}:
        words.take(id, TvMode.unpack(order['cues']));
      case {'do': 'stop'}:
        await _playback.close();
        _cinema?.closeNet();
      default:
        return false;
    }
    return true;
  }

  late final effects = TvEffects(_playback.settings);

  /// Боевой режим телефона действует и здесь. Прежние версии о нём молчат: тогда обычное видео.
  void _follow(Object? mode) {
    final map = mode is Map ? mode : const <Object?, Object?>{}, settings = _playback.settings;
    TvEffects.take(settings, map);
    settings
      ..appearance = map['matrix'] == true ? Appearance.matrix : null
      ..combatMode = map['combat'] == true;
  }

  void _speak(Object? language) {
    if (language is String && language.startsWith('#')) {
      unawaited(_playback.player.setSound(language));
    } else if (language is String) {
      _playback.settings.soundLanguage = language;
    }
  }

  void _open(Video video, Duration at, List<Video> next) {
    _log.notice('${video.id}: прислал телефон, с ${at.inSeconds} с, за ним ${next.length}');
    if (_comeForward?.call() case final work?) unawaited(work);
    // Место на телевизоре помнится своё, а продолжать надо с того, где остановился телефон.
    _playback.places.keep(video.id, at);
    unawaited(_playback.open(video, from: next.isEmpty ? null : [video, ...next]));
  }

  /// Чего ждёт фильм из раздачи: телефон покажет это у себя.
  String? Function() says = () => null;

  /// Как качается раздача: телефон рисует ту же панель, что и у себя.
  Future<Map<String, Object?>?> Function() pulse = () async => null;

  /// На чём здесь остановились: телефон в это время мог спать.
  Map<String, Object?>? Function() last = () => null;

  TvNews get news {
    final state = _playback.state.value, video = _playback.current, isOwn = state.videoId == video?.id;
    return TvNews(
      video: video,
      isPlaying: isOwn && state.isPlaying,
      isLoading: video != null && _playback.problem == null && (_playback.isOpening || !isOwn || state.isLoading),
      isEnded: isOwn && !_playback.isOpening && state.isEnded,
      position: isOwn ? state.position : Duration.zero,
      buffered: isOwn ? state.buffered : Duration.zero,
      duration: video == null ? null : _playback.length,
      problem: _playback.problem,
      sounds: isOwn ? state.sounds : const [],
      says: says(),
      mode: {...TvMode.of(_playback.settings), 'turns': effects.turns, 'voice': voice != null},
    );
  }
}
