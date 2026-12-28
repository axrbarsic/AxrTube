import 'package:flutter/foundation.dart';

import '../cinema/cinema_file.dart';
import '../core/saved_map.dart';
import '../feed/video.dart';
import '../journal/journal.dart';
import '../player/playback.dart';
import '../settings/settings.dart';
import 'last_watched.dart';

export 'last_watched.dart';

/// Что смотрели в этом приложении, на телефоне или на телевизоре. YouTube пополняет свою историю с опозданием
/// и не всегда, а здесь ролик появляется сразу.
class Recent extends ChangeNotifier {
  Recent(this._playback, this._settings, this._memory, {required this.last, this._now = DateTime.now}) {
    _playback.addListener(_look);
    _playback.state.addListener(_look);
  }

  static const _log = AppLog('Watchtime');
  static const _most = 200, _checked = 10;

  final Playback _playback;
  final Settings _settings;
  final SavedMap _memory;
  final DateTime Function() _now;
  String? _noted;

  /// На чём остановились в последний раз: фильм или ролик.
  final LastWatched last;

  void _look() {
    final video = _playback.current, state = _playback.state.value;
    if (video == null) return _noted = null;
    // Открыли, но ещё не играет: это не просмотр.
    if (video.id == _noted || state.videoId != video.id || !state.isPlaying || _playback.isOpening) return;
    if (video.title.isEmpty) return;
    _noted = video.id;
    if (isCinema(video.id) || !_settings.keepsHistory) return;
    final old = _sorted.skip(_most - 1).where((id) => id != video.id);
    _memory.addAll({
      for (final id in old) id: null,
      video.id: {'at': _now().millisecondsSinceEpoch, 'video': video.toCard()},
    });
    notifyListeners();
  }

  int? _at(String id) => switch (_memory[id]) {
    {'at': final int at} => at,
    _ => null,
  };

  /// Сначала последние.
  List<String> get _sorted =>
      [..._memory.keys.where((id) => _at(id) != null)]..sort((one, other) => _at(other)!.compareTo(_at(one)!));

  Video? _video(String id) => switch (_memory[id]) {
    {'video': final Map<String, Object?> card} => Video.fromMap(card),
    _ => null,
  };

  /// Вставляет свои ролики в историю YouTube. Времени просмотра он не говорит, поэтому место подсказывают ролики,
  /// которые есть и там и здесь: просмотренное позже встаёт перед ними.
  List<Video> into(List<Video> site) {
    int? last;
    final anchors = <String>{};
    for (final video in site) {
      final at = _at(video.id);
      // Свежее того, что стоит выше: пересмотрели, а YouTube об этом ещё не знает.
      if (at == null || last != null && at > last) continue;
      anchors.add(video.id);
      last = at;
    }
    final mine = [..._sorted.where((id) => !anchors.contains(id))], ids = mine.toSet();
    final all = <Video>[];
    void put(bool Function(int at) isDue) {
      while (mine.isNotEmpty && isDue(_at(mine.first)!)) {
        if (_video(mine.removeAt(0)) case final video?) all.add(video);
      }
    }

    if (anchors.isEmpty) put((_) => true);
    var left = anchors.length;
    for (final video in site) {
      if (ids.contains(video.id)) continue;
      final isAnchor = anchors.contains(video.id);
      if (isAnchor) put((at) => at > _at(video.id)!);
      all.add(video);
      if (isAnchor && --left == 0) put((_) => true);
    }
    return all;
  }

  /// Дошли ли отметки до YouTube: он отвечает «принято», даже когда не засчитывает.
  void check(List<Video> site) {
    final mine = _sorted.take(_checked).toList(), ids = {for (final video in site) video.id};
    if (mine.isEmpty) return;
    _log.notice('[history] YouTube засчитал ${mine.where(ids.contains).length} из последних ${mine.length}');
  }

  void forget(String id) {
    if (_memory[id] == null) return;
    _memory[id] = null;
    notifyListeners();
  }

  /// Другой человек вошёл в аккаунт: чужое ему не показываем.
  void forgetEverything() {
    last.dismiss();
    _memory.addAll({
      for (final id in [..._memory.keys]) id: null,
    });
    notifyListeners();
  }
}
