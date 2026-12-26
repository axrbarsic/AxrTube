import '../core/saved_map.dart';
import '../feed/video.dart';
import '../feed/watched.dart';

/// На чём остановились и что досмотрено. Хранится на телефоне, последние ролики в конце.
class Places {
  const Places(this._memory);

  static const _remembered = 1000;

  final SavedMap _memory;

  Map<String, Object?> get _places => switch (_memory['places']) {
    final Map<String, Object?> map => map,
    _ => {},
  };

  List<Object?> get _finished => switch (_memory['finished']) {
    final List<Object?> ids => ids,
    _ => const [],
  };

  Duration operator [](String videoId) => Duration(milliseconds: _places[videoId] as int? ?? 0);

  void keep(String videoId, Duration position) {
    final places = {..._places}..remove(videoId);
    places[videoId] = position.inMilliseconds;
    _memory['places'] = Map.fromEntries(places.entries.skip((places.length - _remembered).clamp(0, places.length)));
  }

  /// Дослушан до конца. Начатый заново снова считается непросмотренным.
  bool isFinished(String videoId) => _finished.contains(videoId) && this[videoId] == Duration.zero;

  void finish(String videoId) {
    if (_places.containsKey(videoId)) _memory['places'] = {..._places}..remove(videoId);
    final ids = [..._finished.where((id) => id != videoId), videoId];
    _memory['finished'] = ids.sublist((ids.length - _remembered).clamp(0, ids.length));
  }

  /// Сколько просмотрено на этом телефоне; `null`, если ролик не начинали.
  Watched? watched(Video video) {
    final length = video.duration ?? Duration.zero, stopped = this[video.id];
    if (stopped == Duration.zero) return isFinished(video.id) ? Watched(1, length) : null;
    if (length == Duration.zero) return null;
    final part = stopped.inMilliseconds / length.inMilliseconds;
    return part > 0.01 ? Watched(part.clamp(0, 1).toDouble(), length) : null;
  }
}
