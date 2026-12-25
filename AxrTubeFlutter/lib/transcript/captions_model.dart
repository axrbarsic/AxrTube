import 'dart:async';

import 'package:flutter/foundation.dart';

import '../player/playback.dart';
import '../youtube/player_info.dart';
import 'transcripts.dart';
import 'web_vtt.dart';

/// Субтитры поверх видео: какие есть у ролика и какие выбраны.
class CaptionsModel extends ChangeNotifier {
  CaptionsModel(this._playback, this._transcripts, {required this._onProblem});

  final Playback _playback;
  final Transcripts _transcripts;
  final void Function(String text) _onProblem;
  CaptionTrack? _selected;
  String? _videoId;
  List<Cue> _cues = const [];
  bool _isClosed = false;

  List<CaptionTrack> get tracks => _playback.source?.info.captions ?? const [];

  /// К следующему ролику выбор не переходит.
  CaptionTrack? get selected => _videoId == _playback.current?.id ? _selected : null;

  Future<void> select(CaptionTrack? track) async {
    _selected = track;
    _videoId = _playback.current?.id;
    _cues = const [];
    notifyListeners();
    if (track == null) return;
    try {
      final cues = await _transcripts.track(track);
      if (_isClosed || _selected != track) return;
      _cues = cues;
    } on Exception {
      if (_isClosed || _selected != track) return;
      _selected = null;
      _onProblem('Субтитры не загрузились');
    }
    notifyListeners();
  }

  String? at(Duration position) {
    if (selected == null) return null;
    final place = cueAt(_cues, position);
    return place >= 0 && position < _cues[place].end ? _cues[place].text : null;
  }

  @override
  void dispose() {
    _isClosed = true;
    super.dispose();
  }
}
