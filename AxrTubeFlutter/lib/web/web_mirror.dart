import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../app/services.dart';
import '../journal/journal.dart';
import '../player/playback.dart';
import 'web_pane.dart';

/// Держит видео на странице вровень с телевизором. Главный телевизор: страница повторяет за ним,
/// а паузу, перемотку и выход из полного экрана, сделанные на ней, получает он.
class WebMirror {
  WebMirror(this._services, this._pane) {
    _playback
      ..addListener(_look)
      ..state.addListener(_look);
  }

  static const _log = AppLog('Web');

  /// Так часто страница сверяет место, даже если ничего не изменилось.
  static const _often = Duration(seconds: 2);

  /// Свёрнутому приложению система сама останавливает видео: такая пауза не от человека.
  static const _doubt = Duration(milliseconds: 350);

  final Services _services;
  final WebPane _pane;
  final _since = Stopwatch()..start();
  String? _mark, _id;
  bool _wasOurs = false, _wasShown = false, _isResting = false;
  bool? _played;
  Duration _place = Duration.zero;
  Timer? _pausing;

  Playback get _playback => _services.playback;
  bool get isOn => _mark != null;
  bool isOf(String? id) => isOn && _id == id;

  /// Видео с этой меткой уходит на телевизор под именем [id].
  void hold(String mark, String id, Duration at) {
    _pausing?.cancel();
    _mark = mark;
    _id = id;
    _wasOurs = _wasShown = false;
    _played = null;
    _place = at;
    // Сразу тихо: телевизор вот-вот заговорит сам.
    _say(isPlaying: false);
  }

  /// Страница снова сама по себе; место — то, до которого дошёл телевизор.
  void release() {
    if (!isOn) return;
    _pausing?.cancel();
    _mark = _id = null;
    _pane.pass('free:${jsonEncode({'at': _wasShown ? _place.inMilliseconds / 1000 : -1})}');
  }

  void _say({required bool isPlaying}) {
    _played = isPlaying;
    _since.reset();
    _pane.pass('tie:${jsonEncode({'mark': _mark, 'plays': isPlaying, 'at': _place.inMilliseconds / 1000})}');
  }

  /// Страницу не видно: её видео стоит, но телевизор тут ни при чём.
  void rest({required bool isNeeded}) => _isResting = isNeeded;

  void _look() {
    if (!isOn) return;
    final state = _playback.state.value, isOurs = _playback.current?.id == _id;
    // Ролик ещё только открывается.
    if (!isOurs && !_wasOurs) return;
    _wasOurs = true;
    if (!isOurs || !_services.tv.isOn || _playback.problem != null) return release();
    final isShown = state.videoId == _id;
    // С пульта телевизора видео закрыли.
    if (!isShown && _wasShown && !_playback.isOpening && !state.isLoading) return release();
    if (!isShown) return;
    _wasShown = true;
    final isJump = (state.position - _place).abs() > _often;
    _place = state.position;
    if (state.isPlaying != _played || isJump || _since.elapsed >= _often) _say(isPlaying: state.isPlaying);
  }

  bool get _isAway {
    final life = WidgetsBinding.instance.lifecycleState;
    return _isResting || life != null && life != AppLifecycleState.resumed;
  }

  /// Что человек сделал с видео на странице. `true` — это было о нашем видео.
  bool hear(String? what, String? mark, Duration at) {
    if (!isOn || mark != _mark) return false;
    switch (what) {
      case 'play':
        _pausing?.cancel();
        if (!_isAway && !_playback.state.value.isPlaying) unawaited(_playback.toggle());
      case 'pause' || 'swap':
        _pausing?.cancel();
        _pausing = Timer(_doubt, () {
          if (isOn && !_isAway) unawaited(_playback.pause());
        });
      case 'seek':
        if (!_isAway) unawaited(_playback.player.seek(at));
      case 'small':
        _log.notice('[web] полный экран закрыт: видео возвращается на страницу');
        release();
        unawaited(_playback.close());
      default:
        return false;
    }
    return true;
  }

  void dispose() {
    _pausing?.cancel();
    _playback
      ..removeListener(_look)
      ..state.removeListener(_look);
  }
}
