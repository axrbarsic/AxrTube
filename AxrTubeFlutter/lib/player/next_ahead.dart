import 'dart:async';

import '../feed/video.dart';
import '../journal/journal.dart';
import '../settings/settings.dart';
import 'playback.dart';
import 'stream_store.dart';

/// «Загружать следующее видео»: когда текущему ролику сеть уже не нужна,
/// заранее качается первая минута следующего из «Далее».
class NextAhead {
  NextAhead(this._playback, this._settings, this._resolve, this._store) {
    _playback.state.addListener(_moved);
  }

  static const enough = Duration(minutes: 3);

  final Playback _playback;
  final Settings _settings;
  final Resolve _resolve;
  final StreamStore _store;
  String? _doneFor;

  void _moved() {
    final current = _playback.current;
    if (!_settings.preparesNext || _settings.combatMode || current == null || _playback.isShort) return;
    // Играет телевизор: заранее скачанное на телефон ему не поможет.
    if (_playback.state.value.receiver != null) return;
    if (_playback.isOpening || _doneFor == current.id || _playback.state.value.videoId != current.id) return;
    if (!_playback.isFullyLoaded && _playback.supply < enough) return;
    final next = _playback.queue.next ?? _playback.page?.related.firstOrNull;
    if (next == null || next.id == current.id || next.isLive) return;
    _doneFor = current.id;
    unawaited(_prepare(next));
  }

  Future<void> _prepare(Video video) async {
    try {
      final source = await _resolve(video.id, audioOnly: _playback.isSoundOnly);
      if (source.canKeep) await _store.prepare(source);
    } on Exception catch (error) {
      const AppLog('Player').notice('Следующий ролик заранее не загружен: $error');
    }
  }
}
