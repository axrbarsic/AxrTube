import 'package:flutter/foundation.dart';

import '../cinema/cinema_file.dart';
import '../cinema/web_film.dart';
import '../core/saved_map.dart';
import '../feed/video.dart';
import '../feed/watched.dart';
import '../player/playback.dart';

/// Последнее, что смотрели, и место в нём. Пишется по ходу просмотра, поэтому переживает и вылет, и выгрузку.
class LastWatched extends ChangeNotifier {
  LastWatched(this._playback, this._memory, {this._now = DateTime.now}) {
    _playback.addListener(_look);
    _playback.state.addListener(_look);
  }

  static const _name = 'last', _every = Duration(seconds: 5), _least = Duration(seconds: 5);

  final Playback _playback;
  final SavedMap _memory;
  final DateTime Function() _now;
  Duration _kept = Duration.zero;
  bool _wasPlaying = false;
  String? _id;

  /// Предлагаем только при запуске: закрытый сейчас ролик навязывать незачем.
  bool _isOffered = true;

  Map<String, Object?>? get _last => switch (_memory[_name]) {
    final Map<String, Object?> map when map['video'] is Map<String, Object?> && map['position'] is int => map,
    _ => null,
  };

  Video? get video => switch (_last) {
    final last? => Video.fromMap(last['video']! as Map<String, Object?>),
    _ => null,
  };

  Duration get position => Duration(milliseconds: _last?['position'] as int? ?? 0);
  Duration get length => Duration(milliseconds: _last?['length'] as int? ?? 0);

  /// Что продолжить; `null` — нечего или уже отказались.
  Video? get offer => _isOffered && _playback.current == null ? video : null;

  void _look() {
    final video = _playback.current, state = _playback.state.value;
    if (video == null) return;
    if (_isOffered) {
      _isOffered = false;
      notifyListeners();
    }
    // Адрес видео с сайта к следующему запуску устареет.
    if (isWebFilm(video.id) ||
        _playback.isShort ||
        _playback.isOpening ||
        state.videoId != video.id ||
        video.title.isEmpty) {
      return;
    }
    if (_playback.source?.info.isLive ?? video.isLive) return;
    final at = state.position, wasPlaying = _wasPlaying, isNew = _id != video.id;
    _wasPlaying = state.isPlaying;
    if (state.isEnded || Watched.isEnd(at, _playback.length)) {
      // Досмотрели: продолжать нечего.
      if (_last != null && this.video?.id == video.id) _memory[_name] = null;
      return;
    }
    if (at < _least || !isNew && wasPlaying == state.isPlaying && (at - _kept).abs() < _every) return;
    _id = video.id;
    _kept = at;
    _memory[_name] = {
      'video': video.toCard(),
      'position': at.inMilliseconds,
      'length': _playback.length.inMilliseconds,
      'seen': _now().millisecondsSinceEpoch,
    };
  }

  /// Больше не предлагать.
  void dismiss() {
    _isOffered = false;
    _memory[_name] = null;
    notifyListeners();
  }

  /// Продолжить с того же места: очередь и серии вокруг ролика тоже возвращаются. [openFilm] открывает раздачу
  /// и показывает её сам, [onOpened] — всё остальное.
  Future<void> resume(Future<bool> Function(String id) openFilm, {required VoidCallback onOpened}) async {
    final video = this.video, from = position;
    if (video == null) return;
    // Здесь место записано позже, чем в общей памяти мест.
    _playback.places.keep(video.id, from);
    if (isCinema(video.id) && await openFilm(video.id)) return;
    final place = _playback.queue.videos.indexWhere((one) => one.id == video.id);
    final work = place >= 0 ? _playback.playQueue(place) : _playback.open(video);
    onOpened();
    await work;
  }

  // MARK: Телевизор

  /// Для телефона: что смотрели на телевизоре, пока он спал.
  Map<String, Object?>? toMap() => _last;

  /// Телевизор ушёл в этом же ролике дальше: дальше продолжаем с его места.
  void hear(Object? told) {
    final mine = _last;
    if (mine == null || told is! Map || _playback.current != null) return;
    if (told case {
      'video': {'id': final String id},
      'position': final int position,
      'seen': final int seen,
    } when id == (mine['video']! as Map)['id'] && seen > (mine['seen'] as int? ?? 0)) {
      _memory[_name] = {...mine, 'position': position, 'seen': seen};
      _playback.places.keep(id, Duration(milliseconds: position));
      notifyListeners();
    }
  }
}
