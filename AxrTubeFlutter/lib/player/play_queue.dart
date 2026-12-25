import '../core/saved_map.dart';
import '../feed/video.dart';

/// Ролики, которые поставлены играть друг за другом. Переживает перезапуск приложения.
class PlayQueue {
  PlayQueue(this._memory) {
    if (_memory['queue'] case final List<Object?> saved) {
      _videos = [...saved.whereType<Map<String, Object?>>().map(Video.fromMap)];
    }
  }

  static const capacity = 500;

  final SavedMap _memory;
  List<Video> _videos = const [];

  /// Место играющего ролика; `null`, если он открыт не из очереди.
  int? place;

  List<Video> get videos => _videos;
  Video? get next => switch (place) {
    final now? => _videos.elementAtOrNull(now + 1),
    _ => null,
  };

  void _set(List<Video> videos) {
    _videos = videos;
    _memory['queue'] = videos.isEmpty ? null : [for (final video in videos) video.toMap()];
  }

  /// `true`, если ролик теперь в очереди, даже когда он был там и раньше.
  bool add(Video video) {
    if (_videos.any((other) => other.id == video.id)) return true;
    if (_videos.length >= capacity) return false;
    _set([..._videos, video]);
    return true;
  }

  void replace(List<Video> videos, {required int at}) {
    _set([...videos.take(capacity)]);
    place = at < _videos.length && at >= 0 ? at : null;
  }

  void remove(int index) {
    if (index < 0 || index >= _videos.length) return;
    _set([..._videos]..removeAt(index));
    if (place case final now? when index <= now) place = now - 1;
  }

  void clear() {
    _set(const []);
    place = null;
  }
}
