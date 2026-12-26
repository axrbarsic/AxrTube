import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../feed/feed_view.dart';
import '../feed/wording.dart';
import '../home/chrome.dart';
import '../look/dialogs.dart';
import '../look/glass.dart';
import '../look/look.dart';
import '../look/touch.dart';
import '../player/playback.dart';
import '../settings/storage_screen.dart';
import 'clear_downloads.dart';
import 'downloads_tab.dart';
import 'live_part.dart';
import 'overview.dart';
import 'saved_list.dart';
import 'saved_row.dart';

/// «Сохранённое»: «Смотреть позже» и ролики на телефоне одним списком с фильтрами.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  late final Services _services = Scope.of(context);
  SavedFilter _filter = SavedFilter.all;
  bool _isStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isStarted) return;
    _isStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_services.saves.sync()));
  }

  Future<void> _delete(SavedItem item) async {
    final isSure = await askBelow<bool>(context, title: 'Удалить «${item.video.title}»?', choices: [('Удалить', true)]);
    if (!(isSure ?? false)) return;
    Touch.drop();
    _stop(item.video.id);
    await _services.saves.remove(item.video.id);
  }

  Future<void> _deleteAll() async {
    final isSure = await askBelow<bool>(
      context,
      title: 'Удалить все ролики с телефона?',
      choices: [('Удалить все', true)],
    );
    if (!(isSure ?? false)) return;
    final library = _services.library;
    for (final id in {
      for (final video in library.waiting) video.id,
      for (final sound in library.saved) sound.video.id,
    }) {
      _stop(id);
      _services.saves.removeLocal(id);
    }
    Touch.drop();
  }

  /// Стираемый с телефона ролик доиграть уже не сможет.
  void _stop(String id) {
    if (_services.playback.current?.id == id && _services.library.progress(id) == 1) _services.playback.close();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_services.saves, _services.library, _services.playback]),
    builder: (context, _) {
      final saves = _services.saves, library = _services.library;
      final all = SavedItem.all(library, saves.watchLater, _services.playback.isFinished);
      final items = [...all.where(_filter.includes)];
      return SubPage(
        title: 'Сохранённое',
        actions: [
          PopupMenuButton<VoidCallback>(
            tooltip: 'Ещё',
            icon: const Icon(Icons.more_horiz),
            color: Look.of(context).elevated,
            onSelected: (run) => run(),
            itemBuilder: (_) => [
              PopupMenuItem(value: () => _services.pages.open(const StorageScreen()), child: const Text('Хранилище')),
              if (all.isNotEmpty) PopupMenuItem(value: _deleteAll, child: const Text('Удалить всё с телефона')),
            ],
          ),
        ],
        builder: (context, insets) => RefreshIndicator(
          onRefresh: () => saves.sync(isForced: true),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (saves.didFail)
                SliverToBoxAdapter(
                  child: FeedMessage(
                    text: 'Не удалось обновить «Смотреть позже»',
                    button: 'Повторить',
                    onPressed: () => saves.sync(isForced: true),
                  ),
                ),
              if (all.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.only(top: 108),
                  sliver: SliverToBoxAdapter(
                    child: DownloadsNote(
                      color: Look.of(context).secondary,
                      size: 14,
                      title: 'Здесь пусто',
                      text:
                          'Нажмите «Сохранить» под видео: ролик попадёт в «Смотреть позже» '
                          'и будет доступен без интернета.',
                    ),
                  ),
                )
              else ...[
                SliverToBoxAdapter(child: DownloadStatusRow(library: library)),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Text(
                      '${roughCount(all.length)} · ${Wording.bytes(library.size)}',
                      style: TextStyle(fontSize: 13, color: Look.of(context).secondary),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: ChipRow(
                    items: SavedFilter.values,
                    selected: _filter,
                    title: (filter) => filter.title,
                    onSelect: (filter) => setState(() => _filter = filter),
                  ),
                ),
                if (items.isEmpty)
                  const SliverPadding(
                    padding: EdgeInsets.only(top: 40),
                    sliver: SliverToBoxAdapter(child: Center(child: Text('Ничего не найдено'))),
                  ),
                SliverList.builder(
                  itemCount: items.length,
                  itemBuilder: (_, index) => LivePart(
                    key: ValueKey(items[index].video.id),
                    library: library,
                    videoId: items[index].video.id,
                    builder: (_, part) =>
                        SavedRow(item: items[index].at(part), onDelete: () => unawaited(_delete(items[index]))),
                  ),
                ),
              ],
              if (saves.hasMore)
                SliverToBoxAdapter(
                  child: TextButton(
                    onPressed: saves.isSyncing ? null : saves.more,
                    child: const Text('Загрузить ещё из «Смотреть позже»'),
                  ),
                ),
              SliverPadding(padding: EdgeInsets.only(bottom: insets.bottom + 24)),
            ],
          ),
        ),
      );
    },
  );
}
