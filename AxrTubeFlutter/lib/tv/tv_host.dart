import 'dart:async';

import '../feed/video.dart';
import '../journal/journal.dart';
import '../player/playback.dart';
import 'tv_news.dart';

/// Приложение на телевизоре: исполняет просьбы телефона и рассказывает, что на экране.
/// Ролик дальше играет сам, телефон может уснуть.
class TvHost {
  TvHost(this._playback, {this._comeForward});

  static const _log = AppLog('TV');

  final Playback _playback;

  /// На телевизоре могла включиться заставка.
  final Future<void> Function()? _comeForward;

  /// `null` — просьба непонятна.
  Future<Object?> obey(Object? order) async {
    switch (order) {
      case {'do': 'look'}:
        break;
      case {
            'do': 'open',
            'video': final Map<String, Object?> video,
            'at': final int at,
            'next': final List<Object?> next,
          }
          when video['id'] is String:
        _speak(order['language']);
        _open(Video.fromMap(video), Duration(milliseconds: at), [
          for (final one in next)
            if (one case final Map<String, Object?> map when map['id'] is String) Video.fromMap(map),
        ]);
      case {'do': 'play'}:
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
      case {'do': 'stop'}:
        await _playback.close();
      default:
        return null;
    }
    return news.toMap();
  }

  void _speak(Object? language) {
    if (language is String) _playback.settings.soundLanguage = language;
  }

  void _open(Video video, Duration at, List<Video> next) {
    _log.notice('${video.id}: прислал телефон, с ${at.inSeconds} с, за ним ${next.length}');
    if (_comeForward?.call() case final work?) unawaited(work);
    // Место на телевизоре помнится своё, а продолжать надо с того, где остановился телефон.
    _playback.places.keep(video.id, at);
    unawaited(_playback.open(video, from: next.isEmpty ? null : [video, ...next]));
  }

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
    );
  }
}
