import 'dart:async';

import 'package:flutter/material.dart';

import '../feed/wording.dart';
import '../tv/axr_mark.dart';
import '../look/look.dart';
import '../look/toast.dart';
import 'film_shop.dart';
import 'torrent.dart';

/// Раздачи и фильмы в них. Нажатие на фильм включает его, докачан он или нет.
class TorrentList extends StatelessWidget {
  const TorrentList({required this.shop, required this.toasts, required this.onOpen, super.key});

  final FilmShop shop;

  /// Раздачу с сериями открывают на своей странице.
  final void Function(Torrent torrent) onOpen;
  final Toasts toasts;

  Future<void> _remove(BuildContext context, Torrent torrent) async {
    final withFiles = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Убрать раздачу?'),
        content: Text('${torrent.name}\n\nСкачанное можно оставить или удалить насовсем.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Убрать и удалить файлы')),
          FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Убрать, файлы оставить')),
        ],
      ),
    );
    if (withFiles == null) return;
    await shop.torrents
        .remove(torrent, withFiles: withFiles)
        .catchError((Object error) => toasts.show('Не получилось: $error'));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final torrent in shop.torrents.all) ...[
        Row(
          children: [
            Expanded(
              child: Text(
                torrent.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Look.of(context).primary),
              ),
            ),
            if (torrent.speed > 0)
              Text(
                '↓ ${Wording.bytes(torrent.speed.round())}/с',
                style: TextStyle(fontSize: 13, color: Look.of(context).secondary),
              ),
            IconButton(
              tooltip: 'Убрать',
              icon: Icon(Icons.close, size: 18, color: Look.of(context).secondary),
              onPressed: () => unawaited(_remove(context, torrent)),
            ),
          ],
        ),
        if (torrent.problem case final problem?) Text(problem, style: const TextStyle(color: AxrMark.red)),
        // Сотню серий здесь не перечисляем: у них своя страница.
        if (torrent.films.length > 1)
          _Series(torrent: torrent, onOpen: () => onOpen(torrent))
        else
          for (final file in torrent.films) _File(shop: shop, torrent: torrent, file: file),
        const SizedBox(height: 18),
      ],
    ],
  );
}

class _Series extends StatelessWidget {
  const _Series({required this.torrent, required this.onOpen});

  final Torrent torrent;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), films = torrent.films, saved = films.where(torrent.isWhole).length;
    final loading = films.where(torrent.isLoading).length;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        child: Row(
          spacing: 14,
          children: [
            const Icon(Icons.video_library, size: 30, color: AxrMark.red),
            Expanded(
              child: Text(
                [
                  '${films.length} ${Wording.plural(films.length, 'серия', 'серии', 'серий')}',
                  if (saved > 0) 'скачано $saved',
                  if (loading > 0) 'качается $loading',
                ].join(' · '),
                style: TextStyle(fontSize: 15, color: look.primary),
              ),
            ),
            Icon(Icons.chevron_right, color: look.secondary),
          ],
        ),
      ),
    );
  }
}

class _File extends StatelessWidget {
  const _File({required this.shop, required this.torrent, required this.file});

  final FilmShop shop;
  final Torrent torrent;
  final TorrentFile file;

  @override
  Widget build(BuildContext context) {
    final part = torrent.partOf(file);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => unawaited(shop.play(torrent, file)),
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
                  Text(
                    file.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, color: Look.of(context).primary),
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    // Скачанное у нас везде синее.
                    child: LinearProgressIndicator(
                      value: part,
                      minHeight: 4,
                      color: Look.cached,
                      backgroundColor: Look.of(context).track,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              part >= 1 ? Wording.bytes(file.size) : '${(part * 100).floor()}% из ${Wording.bytes(file.size)}',
              style: TextStyle(fontSize: 13, color: Look.of(context).secondary),
            ),
          ],
        ),
      ),
    );
  }
}
