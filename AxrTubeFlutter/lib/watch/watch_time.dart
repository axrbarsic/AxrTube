import 'dart:async';

import '../cinema/cinema_file.dart';
import '../player/playback.dart';
import '../settings/settings.dart';
import '../youtube/player_info.dart';
import 'watch_reports.dart';

class _Visit {
  _Visit(this.video, this.links);

  final String video, code = WatchReports.code();

  /// Адреса приходят позже самого ролика.
  final Future<ReportLinks?> links;
  Duration position = Duration.zero;

  /// Ответ плееру о том же ролике: из него берутся запасные адреса.
  PlayerInfo? info;

  /// Начало ещё не отправленного отрезка; `null`, пока не ушла первая отметка.
  Duration? from;
}

/// Сообщает YouTube, какой отрезок ролика просмотрен: на паузе, при смене ролика и сворачивании.
class WatchTime {
  WatchTime(this._playback, this._settings, this._reports) {
    _playback.addListener(_changed);
    _playback.state.addListener(_moved);
  }

  static const _soon = Duration(seconds: 10), _every = Duration(minutes: 2);

  final Playback _playback;
  final Settings _settings;
  final WatchReports _reports;
  _Visit? _visit;
  bool _wasPlaying = false;

  /// Что смотрят на телевизоре, он сообщает сам.
  bool get _isElsewhere => _playback.state.value.receiver?.isApp ?? false;

  void _changed() {
    final id = _playback.current?.id;
    if (id == _visit?.video) return;
    unawaited(checkpoint());
    _wasPlaying = false;
    _visit = id == null || isCinema(id) || !_settings.keepsHistory || _isElsewhere
        ? null
        : _Visit(id, _reports.links(id));
  }

  void _moved() {
    final now = _playback.state.value, visit = _visit;
    if (visit == null || now.videoId != visit.video || _isElsewhere) return;
    visit.position = now.position;
    if (_playback.source?.info case final info? when info.videoId == visit.video) visit.info ??= info;
    // Не только на паузе: приложение могут закрыть, а ролик уже должен быть в истории.
    final isDue =
        now.isPlaying && now.position - (visit.from ?? Duration.zero) >= (visit.from == null ? _soon : _every);
    if (isDue || _wasPlaying && !now.isPlaying && !now.isLoading) unawaited(checkpoint());
    if (!now.isLoading) _wasPlaying = now.isPlaying;
  }

  Future<void> checkpoint() async {
    final visit = _visit;
    // Ролик могли закрыть, не дождавшись звука: ноль не должен стереть прежнюю отметку.
    if (visit == null || !_settings.keepsHistory || visit.position == Duration.zero) return;
    final isFirst = visit.from == null, to = visit.position;
    // Отрезок считается от нуля: отрезок нулевой длины YouTube отбрасывает вместе с местом остановки.
    final from = visit.from ?? Duration.zero;
    if (from == to) return;
    // Сдвигаем до отправки: пока она идёт, может начаться другой ролик.
    visit.from = to;
    final links = await visit.links ?? WatchReports.spare(visit.video, visit.info);
    if (isFirst) await _reports.started(links, visit.video, visit.code);
    // После перемотки назад отрезок вышел бы вывернутым.
    if (to > from) await _reports.watched(links, visit.video, visit.code, from: from, to: to);
  }

  void dispose() {
    _playback.removeListener(_changed);
    _playback.state.removeListener(_moved);
  }
}
