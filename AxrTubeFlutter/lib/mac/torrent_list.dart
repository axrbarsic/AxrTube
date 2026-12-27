import 'dart:async';

import 'package:flutter/material.dart';

import '../feed/wording.dart';
import '../tv/axr_mark.dart';
import 'film_desk.dart';
import 'torrent.dart';

/// Раздачи и фильмы в них. Нажатие на фильм включает его, докачан он или нет.
class TorrentList extends StatelessWidget {
  const TorrentList({required this.desk, super.key});

  final FilmDesk desk;

  Future<void> _remove(BuildContext context, Torrent torrent) async {
    final withFiles = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Убрать раздачу?'),
        content: Text('${torrent.name}\n\nСкачанное можно оставить в папке «Фильмы» или удалить насовсем.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Убрать и удалить файлы')),
          FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Убрать, файлы оставить')),
        ],
      ),
    );
    if (withFiles == null) return;
    await desk.torrents
        .remove(torrent, withFiles: withFiles)
        .catchError((Object error) => desk.toasts.show('Не получилось: $error'));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final torrent in desk.torrents.all) ...[
        Row(
          children: [
            Expanded(
              child: Text(
                torrent.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            if (torrent.speed > 0)
              Text(
                '↓ ${Wording.bytes(torrent.speed.round())}/с',
                style: const TextStyle(fontSize: 13, color: Colors.white70),
              ),
            IconButton(
              tooltip: 'Убрать',
              icon: const Icon(Icons.close, size: 18, color: Colors.white54),
              onPressed: () => unawaited(_remove(context, torrent)),
            ),
          ],
        ),
        if (torrent.problem case final problem?) Text(problem, style: const TextStyle(color: AxrMark.red)),
        for (final file in torrent.films) _File(desk: desk, torrent: torrent, file: file),
        const SizedBox(height: 18),
      ],
    ],
  );
}

class _File extends StatelessWidget {
  const _File({required this.desk, required this.torrent, required this.file});

  final FilmDesk desk;
  final Torrent torrent;
  final TorrentFile file;

  @override
  Widget build(BuildContext context) {
    final part = torrent.partOf(file);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => unawaited(desk.play(torrent, file)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        child: Row(
          spacing: 14,
          children: [
            const Icon(Icons.play_circle_fill, size: 34, color: AxrMark.red),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    // Скачанное у нас везде синее.
                    child: LinearProgressIndicator(
                      value: part,
                      minHeight: 4,
                      color: const Color(0xFF3EA6FF),
                      backgroundColor: Colors.white12,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              part >= 1 ? Wording.bytes(file.size) : '${(part * 100).floor()}% из ${Wording.bytes(file.size)}',
              style: const TextStyle(fontSize: 13, color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }
}
