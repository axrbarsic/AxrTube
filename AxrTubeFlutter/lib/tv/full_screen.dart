import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/device.dart';
import '../journal/journal.dart';
import '../player/playback.dart';

/// Телевизор показывает ролик только во весь экран. Ушли из приложения — пауза; ролик пустили снова, пока его
/// не видно, — приложение возвращается на экран. Звука без картинки не бывает.
class FullScreen {
  FullScreen(this._playback, this._device, {this.wait = const Duration(seconds: 2)}) {
    _life = AppLifecycleListener(onHide: _left, onShow: _returned);
    _playback.state.addListener(_look);
  }

  static const _log = AppLog('TV');

  final Playback _playback;
  final Device _device;

  /// Столько даём прежней просьбе: пауза исполняется не мгновенно, а экран открывается не сразу.
  final Duration wait;

  late final AppLifecycleListener _life;
  Timer? _check;
  bool _isHidden = false;

  /// Ушли, пока ролик ещё загружался: заиграет — остановим, а не выскочим на экран.
  bool _mustStop = false;

  void _left() {
    _isHidden = true;
    _mustStop = !_playback.state.value.isPlaying && (_playback.isOpening || _playback.state.value.isLoading);
    unawaited(_playback.pause());
  }

  void _returned() {
    _isHidden = _mustStop = false;
    _look();
  }

  bool get _isLost => _isHidden && _playback.state.value.isPlaying;

  void _look() {
    if (!_isLost) {
      _check?.cancel();
      _check = null;
      return;
    }
    if (_mustStop) {
      _mustStop = false;
      return unawaited(_playback.pause());
    }
    _check ??= Timer(wait, _bring);
  }

  void _bring() {
    _log.notice('[tv] ролик идёт, а экрана нет: возвращаю на экран');
    unawaited(_device.comeForward());
    _check = Timer(wait * 2, () {
      _check = null;
      if (!_isLost) return;
      _log.notice('[tv] на экран не пустили, ставлю на паузу');
      unawaited(_playback.pause());
    });
  }

  void dispose() {
    _check?.cancel();
    _playback.state.removeListener(_look);
    _life.dispose();
  }
}
