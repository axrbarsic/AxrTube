import 'dart:async';

import 'package:flutter/foundation.dart';

import '../journal/journal.dart';
import '../player/playback.dart';
import '../player/receiver.dart';

/// Телефон озвучивает ролик для телевизора. Свёрнутое приложение система усыпляет за секунды, и голос там кончился бы
/// вместе с запасом, поэтому на это время просим не засыпать. На паузе отпускаем: батарея дороже.
class TvHold {
  TvHold(
    this._playback, {
    required this._isTalking,
    required this._keep,
    required this._onChange,
    this.patience = const Duration(minutes: 5),
  }) {
    _playback.state.addListener(look);
  }

  static const _log = AppLog('TV');

  final Playback _playback;

  /// Голос включён, скачан, а телевизор умеет им говорить.
  final bool Function() _isTalking;
  final Future<void> Function({required bool isNeeded}) _keep;
  final VoidCallback _onChange;

  /// Столько ждём между роликами, на паузе и пока связь пропала.
  final Duration patience;
  Timer? _leaving;

  bool isOn = false;

  /// С экрана дозор просим заново: систему мог прервать звонок.
  void look({bool isBack = false}) {
    final receiver = _playback.state.value.receiver;
    if (receiver == null || !receiver.isApp || !_isTalking()) return _leave();
    if (receiver.stage == ReceiverStage.playing && _playback.state.value.isPlaying) {
      _leaving?.cancel();
      _leaving = null;
      if (!isOn || isBack) _set(isOn: true);
    } else if (isOn) {
      _leaving ??= Timer(patience, _leave);
    }
  }

  void _leave() {
    _leaving?.cancel();
    _leaving = null;
    if (isOn) _set(isOn: false);
  }

  void _set({required bool isOn}) {
    final isNew = isOn != this.isOn;
    this.isOn = isOn;
    unawaited(_ask(isOn: isOn));
    if (!isNew) return;
    _log.notice(isOn ? '[tv] голос для телевизора: телефон не засыпает' : '[tv] телефону можно спать');
    _onChange();
  }

  Future<void> _ask({required bool isOn}) async {
    try {
      await _keep(isNeeded: isOn);
    } on Exception catch (error) {
      _log.error('[tv] не засыпать не вышло: $error');
    }
  }

  void dispose() {
    _playback.state.removeListener(look);
    _leave();
  }
}
