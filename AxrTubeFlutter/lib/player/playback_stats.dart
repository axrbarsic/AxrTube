import 'package:flutter/material.dart';

import '../youtube/source_resolver.dart';
import 'playback.dart';

/// Что служба знает о потоке.
typedef StreamStats = ({int width, int height, String? codec, int bitrate, int network, int dropped, int stalls});

/// «Статистика для сисадминов»: включается в настройках плеера и живёт до закрытия приложения.
class PlaybackStats extends ChangeNotifier {
  PlaybackStats(this._playback) {
    _playback.addListener(_opened);
    _playback.state.addListener(_moved);
  }

  final Playback _playback;
  final _clock = Stopwatch();
  String? _videoId;
  Duration? _start, _full;
  bool isShown = false;

  void toggle() {
    isShown = !isShown;
    notifyListeners();
  }

  void _opened() {
    if (_playback.current?.id == _videoId) return;
    _videoId = _playback.current?.id;
    _start = _full = null;
    _clock
      ..reset()
      ..start();
  }

  void _moved() {
    final now = _playback.state.value, stats = now.stats;
    if (now.videoId != _videoId || !now.isPlaying) return;
    _start ??= _clock.elapsed;
    final wanted = _playback.settings.quality ?? now.pictures.firstOrNull?.height;
    if (stats != null && wanted != null && stats.height >= wanted) _full ??= _clock.elapsed;
  }

  List<(String, String)> get rows {
    final state = _playback.state.value, stats = state.stats, source = _playback.source;
    final quality = _playback.settings.quality;
    final client = SourceResolver.ladder.where((client) => client.agent == source?.agent).firstOrNull;
    final isFile = source?.url.isScheme('file') ?? false;
    return [
      for (final (name, value) in [
        ('Ролик', _playback.current?.id),
        ('Картинка', (stats?.width ?? 0) > 0 ? '${stats!.width}×${stats.height}' : null),
        (
          'Выбрано',
          quality == null
              ? 'Авто'
              : '${state.pictures.where((size) => size.height == quality).firstOrNull?.label ?? quality}p',
        ),
        ('Кодек', stats?.codec?.split('.').first),
        ('Битрейт потока', _speed(stats?.bitrate ?? 0)),
        ('Скорость сети', _speed(stats?.network ?? 0)),
        ('Потеряно кадров', '${stats?.dropped ?? 0}'),
        ('Остановок', '${stats?.stalls ?? 0}'),
        ('Старт', _seconds(_start)),
        ('Полное качество', _seconds(_full)),
        ('Источник', isFile ? 'Телефон' : client?.name),
        ('Сервер', isFile ? null : source?.url.host),
      ])
        (name, value == null || value.isEmpty ? '—' : value),
    ];
  }

  static String? _speed(int bits) {
    if (bits <= 0) return null;
    if (bits < 1000000) return '${bits ~/ 1000} кбит/с';
    return '${(bits / 1e6).toStringAsFixed(1).replaceFirst('.', ',')} Мбит/с';
  }

  static String? _seconds(Duration? time) =>
      time == null ? null : '${(time.inMilliseconds / 1000).toStringAsFixed(2).replaceFirst('.', ',')} с';

  @override
  void dispose() {
    _playback.removeListener(_opened);
    _playback.state.removeListener(_moved);
    super.dispose();
  }
}

/// Окно со статистикой поверх видео; касаний не ловит.
class StatsPanel extends StatelessWidget {
  const StatsPanel({required this.rows, super.key});

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: Alignment.topLeft,
      child: Container(
        margin: const EdgeInsets.fromLTRB(20, 30, 20, 0),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xB8000000), borderRadius: BorderRadius.circular(10)),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.topLeft,
          child: DefaultTextStyle(
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.4, color: Colors.white),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (name, _) in rows) Text(name, style: const TextStyle(color: Color(0x99FFFFFF))),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [for (final (_, value) in rows) Text(value, maxLines: 1)],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
