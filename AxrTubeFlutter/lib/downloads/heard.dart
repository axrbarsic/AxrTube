import '../core/saved_map.dart';
import '../player/playback.dart';

/// Сколько скачанного ролика действительно прозвучало. Перемотка к концу — ещё не просмотр:
/// иначе «Удалять просмотренное» стёрло бы то, чего человек не слышал.
class Heard {
  Heard(this._playback, this._memory, {required this.isSaved, required this.onHeard, DateTime Function()? now})
    : _now = now ?? DateTime.now {
    _playback.addListener(_moved);
    _playback.state.addListener(_heard);
  }

  static const _enough = 0.92, _shortest = Duration(seconds: 30), _longestStep = Duration(seconds: 5), _most = 512;

  final Playback _playback;
  final SavedMap _memory;
  final bool Function(String videoId) isSaved;

  /// Ролик прослушан, и с него ушли.
  final void Function(String videoId) onHeard;
  final DateTime Function() _now;
  String? _id;

  /// Начало и конец каждого прозвучавшего отрезка, в секундах и по порядку.
  var _parts = <(double, double)>[];
  Duration _length = Duration.zero;
  (Duration, DateTime)? _last;

  void _moved() {
    final id = _playback.current?.id;
    if (id == _id) return;
    if (_id case final left? when isSaved(left)) {
      final isHeard = _length > _shortest && _sum >= _length.inMilliseconds / 1000 * _enough;
      _memory[left] = isHeard || _parts.isEmpty
          ? null
          : [
              for (final (from, to) in _parts) ...[from, to],
            ];
      if (isHeard) onHeard(left);
    }
    _id = id;
    _last = null;
    _length = Duration.zero;
    _parts = switch (id == null ? null : _memory[id]) {
      final List<Object?> ends => [
        for (var at = 0; at + 1 < ends.length; at += 2)
          ((ends[at]! as num).toDouble(), (ends[at + 1]! as num).toDouble()),
      ],
      _ => [],
    };
  }

  double get _sum => _parts.fold(0, (sum, part) => sum + part.$2 - part.$1);

  void _heard() {
    final now = _playback.state.value, at = _now(), before = _last;
    if (now.videoId != _id || !now.isPlaying || _playback.isOpening) {
      _last = null;
      return;
    }
    _last = (now.position, at);
    if (now.duration case final length?) _length = length;
    if (before == null) return;
    final spent = at.difference(before.$2), step = (now.position - before.$1).inMilliseconds / 1000;
    final expected = spent.inMilliseconds / 1000 * _playback.speed;
    if (spent > _longestStep || step <= 0 || (step - expected).abs() > 0.3 + expected * 0.15) return;
    _add(before.$1.inMilliseconds / 1000, now.position.inMilliseconds / 1000);
  }

  void _add(double from, double to) {
    final apart = [..._parts.where((part) => part.$2 < from || part.$1 > to)];
    if (apart.length == _parts.length && _parts.length >= _most) return;
    for (final (start, end) in _parts.where((part) => part.$2 >= from && part.$1 <= to)) {
      if (start < from) from = start;
      if (end > to) to = end;
    }
    _parts = [...apart, (from, to)]..sort((a, b) => a.$1.compareTo(b.$1));
  }
}
