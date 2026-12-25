import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../feed/video_card.dart';
import '../feed/wording.dart';
import '../home/chrome.dart';
import '../look/look.dart';
import '../look/press.dart';
import 'clear_downloads.dart';
import 'overview.dart';

/// Вкладка «Скачанное» боевого режима: всё, что лежит на телефоне и играет без сети.
class DownloadsTab extends StatelessWidget {
  const DownloadsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final library = Scope.of(context).library;
    return TabPage(
      builder: (context, insets) => ListenableBuilder(
        listenable: library,
        builder: (context, _) {
          final waiting = library.waiting, videos = [...waiting, for (final sound in library.saved) sound.video];
          if (videos.isEmpty) {
            return ListView(
              padding: insets.copyWith(top: insets.top + 108),
              children: const [_Empty()],
            );
          }
          return ListView.builder(
            padding: insets.copyWith(bottom: insets.bottom + 24),
            itemCount: videos.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  children: [
                    DownloadStatusRow(library: library),
                    _Summary(text: '${roughCount(videos.length)} · ${Wording.bytes(library.size)}'),
                  ],
                );
              }
              final video = videos[index - 1].timeless;
              return VideoCard(key: ValueKey(video.id), video: video, onSelect: () => openVideo(context, video));
            },
          );
        },
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 13, color: look.secondary)),
          ),
          Press(
            squeezes: false,
            onTap: () => askToClearDownloads(context),
            child: SizedBox(
              height: 40,
              child: Row(
                spacing: 5,
                children: [
                  Icon(Icons.delete_outline, size: 17, color: look.accent),
                  Text(
                    'Очистить',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: look.accent),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => DownloadsNote(
    color: Look.of(context).accent,
    title: 'Пока ничего не скачано',
    text:
        'Проведите по ролику влево — звук скачается целиком и будет играть без интернета. '
        'Вправо — откроется стенограмма.',
  );
}

/// Пустой список скачанного или сохранённого.
class DownloadsNote extends StatelessWidget {
  const DownloadsNote({required this.color, required this.title, required this.text, this.size = 15, super.key});

  final Color color;
  final double size;
  final String title, text;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.arrow_circle_down_outlined, size: 58, color: color),
            Text(
              title,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: look.primary),
            ),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: size, height: 20 / 15, color: look.secondary),
            ),
          ],
        ),
      ),
    );
  }
}
