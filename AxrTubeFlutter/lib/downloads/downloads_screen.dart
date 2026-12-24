import 'package:flutter/material.dart';

import '../app/look.dart';
import '../app/services.dart';
import '../feed/feed_view.dart';
import '../feed/video_card.dart';

String megabytes(int bytes) => '${(bytes / (1 << 20)).toStringAsFixed(1).replaceFirst('.', ',')} МБ';

/// Скачанный звук и очередь закачки. Работает без сети.
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = Scope.of(context).library;
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final saved = library.saved, waiting = library.waiting;
        final videos = [for (final sound in saved) sound.video];
        return Scaffold(
          appBar: AppBar(
            title: const Text('Скачанное'),
            actions: [
              if (saved.isNotEmpty) ...[
                Text(megabytes(library.size), style: const TextStyle(color: Look.quiet)),
                IconButton(
                  icon: const Icon(Icons.delete_sweep_outlined),
                  tooltip: 'Удалить всё',
                  onPressed: () => _askToClear(context),
                ),
              ],
            ],
          ),
          body: saved.isEmpty && waiting.isEmpty
              ? const Notice(text: 'Проведите по ролику влево, и его звук сохранится на телефоне')
              : ListView(
                  itemExtent: VideoCard.height,
                  children: [
                    for (final video in waiting) VideoCard(video: video, from: waiting),
                    for (final video in videos) VideoCard(video: video, from: videos),
                  ],
                ),
        );
      },
    );
  }

  Future<void> _askToClear(BuildContext context) async {
    final library = Scope.of(context).library;
    final isSure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Удалить весь скачанный звук?'),
        content: Text('Освободится ${megabytes(library.size)}. Вернуть файлы можно будет только новой закачкой.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Удалить')),
        ],
      ),
    );
    if (isSure ?? false) library.clear();
  }
}
