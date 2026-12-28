import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../look/look.dart';
import '../look/press.dart';
import 'episode.dart';
import 'episode_row.dart';
import 'series.dart';
import 'torrent.dart';

/// Под играющей серией — остальные серии сезона: включить другую можно, не уходя со страницы.
class FilmEpisodes extends StatefulWidget {
  const FilmEpisodes({required this.torrent, required this.current, super.key});

  final Torrent torrent;

  /// Номер, под которым приложение помнит играющую серию.
  final String current;

  @override
  State<FilmEpisodes> createState() => _FilmEpisodesState();
}

class _FilmEpisodesState extends State<FilmEpisodes> {
  /// В сезоне бывает сотня серий: сразу показываем соседние, остальные по просьбе.
  static const _some = 12, _more = 24;

  late final _services = Scope.of(context);
  late final _shop = _services.films!;
  late final _series = Series(widget.torrent.episodes, _services.playback.places);
  int _count = _some;
  bool _isReady = false;

  @override
  void initState() {
    super.initState();
    unawaited(_meet());
  }

  Future<void> _meet() async {
    await _series.meet((file) => _shop.idOf(widget.torrent, file));
    if (mounted) setState(() => _isReady = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isReady) return const SizedBox.shrink();
    final torrent = widget.torrent, look = Look.of(context);
    final now = _series.all.where((one) => _series.idOf(one) == widget.current).firstOrNull;
    final season = _series.of(now?.season), shown = around(season, now, _count);
    final hasSeasons = _series.seasons.length > 1 && now?.season != null;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hasSeasons ? 'Сезон ${now!.season}' : 'Серии',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: look.primary),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ListenableBuilder(
              listenable: Listenable.merge([_shop, _shop.torrents]),
              builder: (context, _) => Column(
                children: [
                  for (final episode in shown)
                    EpisodeRow(
                      episode: episode,
                      part: torrent.partOf(episode.file),
                      isLoading: torrent.isLoading(episode.file),
                      isCurrent: episode == now,
                      watched: _series.watched(episode),
                      onPlay: () => episode == now ? null : unawaited(_shop.play(torrent, episode.file)),
                      onSave: () => unawaited(_shop.save(torrent, [episode.file])),
                      onHold: () => unawaited(_shop.hold(torrent, [episode.file])),
                    ),
                ],
              ),
            ),
          ),
          if (shown.length < season.length)
            Press(
              onTap: () => setState(() => _count += _more),
              child: SizedBox(
                height: 44,
                child: Center(
                  child: Text('Показать ещё', style: TextStyle(fontSize: 15, color: look.accent)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Одна серия до играющей и следующие за ней; у конца сезона — последние.
  static List<Episode> around(List<Episode> season, Episode? now, int count) {
    if (season.length <= count) return season;
    final at = now == null ? 0 : season.indexOf(now) - 1 - (count - _some) ~/ 2;
    final from = at.clamp(0, season.length - count);
    return season.sublist(from, from + count);
  }
}
