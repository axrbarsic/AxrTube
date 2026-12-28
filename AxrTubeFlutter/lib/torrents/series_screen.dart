import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../feed/wording.dart';
import '../home/chrome.dart';
import '../look/glass.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../tv/axr_mark.dart';
import 'episode.dart';
import 'episode_row.dart';
import 'series.dart';
import 'torrent.dart';

/// Раздача с многими сериями: сезоны, поиск, «продолжить» и закачка впрок.
class SeriesScreen extends StatefulWidget {
  const SeriesScreen({required this.torrent, super.key});

  final Torrent torrent;

  @override
  State<SeriesScreen> createState() => _SeriesScreenState();
}

class _SeriesScreenState extends State<SeriesScreen> {
  /// С такого числа серий искать глазами уже неудобно.
  static const _many = 15;

  late final _services = Scope.of(context);
  late final _shop = _services.films!;
  late final _series = Series(widget.torrent.episodes, _services.playback.places);
  final _text = TextEditingController();
  final _scroll = ScrollController();
  int? _season;
  bool _isReady = false;

  Torrent get _torrent => widget.torrent;

  @override
  void initState() {
    super.initState();
    unawaited(_meet());
  }

  /// Пока не узнали, что уже смотрели, предлагать «продолжить» рано.
  Future<void> _meet() async {
    await _series.meet((file) => _shop.idOf(_torrent, file));
    if (!mounted) return;
    setState(() {
      _isReady = true;
      _season = _series.next.season;
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _select(int? season) {
    setState(() => _season = season);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) => SubPage(
    title: _torrent.name,
    builder: (context, insets) => !_isReady
        ? const SizedBox.shrink()
        : ListenableBuilder(
            listenable: Listenable.merge([_shop, _shop.torrents, _services.playback, _text]),
            builder: (context, _) => _list(context, insets),
          ),
  );

  Widget _list(BuildContext context, EdgeInsets insets) {
    final hasSearch = _series.all.length >= _many, isSearching = _text.text.trim().isNotEmpty;
    final shown = isSearching ? _series.find(_text.text) : _series.of(_season),
        current = _services.playback.current?.id;
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverToBoxAdapter(child: _resume(context)),
        if (hasSearch) SliverToBoxAdapter(child: _search(context)),
        if (!isSearching && _series.seasons.length > 1)
          SliverToBoxAdapter(
            child: ChipRow<int?>(
              items: _series.seasons,
              selected: _season,
              title: (season) => season == null ? 'Остальное' : 'Сезон $season',
              onSelect: _select,
            ),
          ),
        SliverToBoxAdapter(child: _summary(context, shown)),
        SliverPadding(
          padding: EdgeInsets.only(bottom: insets.bottom + 16),
          sliver: SliverFixedExtentList.builder(
            itemExtent: EpisodeRow.height,
            itemCount: shown.length,
            itemBuilder: (context, index) {
              final episode = shown[index], file = episode.file;
              return EpisodeRow(
                episode: episode,
                part: _torrent.partOf(file),
                isLoading: _torrent.isLoading(file),
                isCurrent: _series.idOf(episode) == current,
                watched: _series.watched(episode),
                showsSeason: isSearching && _series.seasons.length > 1,
                onPlay: () => unawaited(_shop.play(_torrent, file)),
                onSave: () => unawaited(_shop.save(_torrent, [file])),
                onHold: () => unawaited(_shop.hold(_torrent, [file])),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _resume(BuildContext context) {
    final next = _series.next, work = _shop.work;
    final season = next.season != null && _series.seasons.length > 1 ? 'сезон ${next.season}, ' : '';
    final name = '$season${next.number == null ? next.label : 'серия ${next.number}'}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Press(
        onTap: work == null ? () => unawaited(_shop.play(_torrent, next.file)) : null,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(color: AxrMark.red, borderRadius: BorderRadius.circular(24)),
          child: Text(
            work ?? (_series.isStarted ? 'Продолжить: $name' : 'Смотреть: $name'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
          ),
        ),
      ),
    );
  }

  Widget _search(BuildContext context) {
    final look = Look.of(context);
    return Container(
      height: 40,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(12)),
      child: Row(
        spacing: 8,
        children: [
          Icon(Icons.search, size: 20, color: look.secondary),
          Expanded(
            child: TextField(
              controller: _text,
              autocorrect: false,
              style: TextStyle(fontSize: 15, color: look.primary),
              decoration: InputDecoration(
                hintText: 'Номер или название серии',
                hintStyle: TextStyle(color: look.secondary),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          if (_text.text.isNotEmpty)
            IconPress(Icons.close, label: 'Очистить', color: look.secondary, size: 18, side: 40, onTap: _text.clear),
        ],
      ),
    );
  }

  /// Сколько серий и что с ними можно сделать сразу.
  Widget _summary(BuildContext context, List<Episode> shown) {
    final look = Look.of(context), files = [for (final episode in shown) episode.file];
    final missing = files.where((file) => !_torrent.isWhole(file)).toList();
    final loading = missing.where(_torrent.isLoading).toList();
    final waiting = missing.where((file) => !_torrent.isLoading(file)).toList();
    final size = waiting.fold(0, (sum, file) => sum + file.size);
    final count = '${files.length} ${Wording.plural(files.length, 'серия', 'серии', 'серий')}';
    final saved = files.length - missing.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              [
                count,
                if (saved > 0) 'скачано $saved',
                if (loading.isNotEmpty) 'качается ${loading.length}',
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: look.secondary),
            ),
          ),
          if (loading.isNotEmpty)
            TextButton(onPressed: () => unawaited(_shop.hold(_torrent, loading)), child: const Text('Остановить'))
          else if (waiting.isNotEmpty)
            TextButton(
              onPressed: () => unawaited(_shop.save(_torrent, waiting)),
              child: Text('Скачать все, ${Wording.bytes(size)}'),
            ),
        ],
      ),
    );
  }
}
