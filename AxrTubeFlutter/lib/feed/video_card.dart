import 'package:flutter/material.dart';

import '../app/look.dart';
import '../app/open_video.dart';
import '../app/services.dart';
import '../channel/channel_screen.dart';
import '../transcript/transcript_screen.dart';
import 'video.dart';
import 'wording.dart';

/// Карточка ролика, одинаковой высоты во всех списках.
/// Свайп влево качает звук, вправо открывает стенограмму.
class VideoCard extends StatelessWidget {
  const VideoCard({required this.video, required this.from, this.onRemove, super.key});

  static const height = 104.0;

  final Video video;

  /// Список, из которого открыт ролик: он станет очередью.
  final List<Video> from;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context);
    return Dismissible(
      key: ValueKey(video.id),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.endToStart) {
          services.library.download(video);
        } else {
          _openTranscript(context);
        }
        return false;
      },
      background: const _SwipeHint(icon: Icons.notes, side: Alignment.centerLeft),
      secondaryBackground: const _SwipeHint(icon: Icons.download, side: Alignment.centerRight),
      child: ListenableBuilder(
        listenable: Listenable.merge([services.library, services.playback]),
        builder: (context, _) {
          final isCurrent = services.playback.current?.id == video.id;
          return Material(
            color: isCurrent ? Look.surface : Look.background,
            child: InkWell(
              onTap: () => openVideo(context, video, from: from),
              onLongPress: () => _showMenu(context),
              child: SizedBox(
                height: height,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Cover(video: video),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _About(video: video, isCurrent: isCurrent),
                      ),
                      IconButton(
                        icon: const Icon(Icons.more_vert, size: 20),
                        tooltip: 'Действия',
                        onPressed: () => _showMenu(context),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _openTranscript(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TranscriptScreen(video: video)));

  void _showMenu(BuildContext context) {
    final library = Scope.of(context).library, progress = library.progress(video.id);
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (sheet) {
        Widget item(IconData icon, String name, VoidCallback action) => ListTile(
          leading: Icon(icon),
          title: Text(name),
          onTap: () {
            Navigator.pop(sheet);
            action();
          },
        );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (progress == null) item(Icons.download, 'Скачать звук', () => library.download(video)),
              if (progress != null && progress < 1)
                item(Icons.close, 'Отменить закачку', () => library.cancel(video.id)),
              if (library[video.id]?.isFresh ?? false)
                item(Icons.push_pin_outlined, 'Оставить насовсем', () => library.download(video)),
              if (progress == 1)
                item(Icons.delete_outline, 'Удалить с телефона', onRemove ?? () => library.remove(video.id)),
              item(Icons.notes, 'Стенограмма', () => _openTranscript(context)),
              if (video.channelId case final id?)
                item(Icons.person_outline, 'Канал', () => openChannel(context, id, video.channel)),
            ],
          ),
        );
      },
    );
  }
}

class _SwipeHint extends StatelessWidget {
  const _SwipeHint({required this.icon, required this.side});

  final IconData icon;
  final Alignment side;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Look.surface,
    child: Align(
      alignment: side,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 28), child: Icon(icon)),
    ),
  );
}

class _About extends StatelessWidget {
  const _About({required this.video, required this.isCurrent});

  final Video video;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final library = Scope.of(context).library;
    final problem = library.problems[video.id];
    final facts = [if (video.views case final views?) Wording.views(views), ?video.published];
    const small = TextStyle(fontSize: 12, color: Look.quiet);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          video.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: isCurrent ? Look.mint : null),
        ),
        const SizedBox(height: 4),
        Text(video.channel, maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
        Text(
          problem ?? facts.join(' • '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: problem == null ? small : small.copyWith(color: Look.watched),
        ),
      ],
    );
  }
}

/// Обложка: длительность, полоса просмотра, рамка у скачанного.
class _Cover extends StatelessWidget {
  const _Cover({required this.video});

  static const _width = 156.0, _height = 88.0;

  final Video video;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context);
    final loaded = services.library.progress(video.id);
    final here = services.playback.watched(video), watched = here > 0 ? here : video.progress ?? 0;
    final mark = switch (video) {
      Video(isLive: true) => 'ЭФИР',
      Video(isUpcoming: true) => 'СКОРО',
      Video(:final duration?) => Wording.clock(duration),
      _ => null,
    };
    return Container(
      width: _width,
      height: _height,
      foregroundDecoration: loaded == 1
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Look.loaded),
            )
          : null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Look.surface),
            Image.network(
              '${video.cover}',
              fit: BoxFit.cover,
              // Полный размер картинки списку не нужен, а память занимает.
              cacheWidth: (_width * MediaQuery.devicePixelRatioOf(context)).round(),
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
            if (mark != null)
              Align(
                alignment: Alignment.bottomRight,
                child: Container(
                  margin: const EdgeInsets.all(6),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: video.isLive ? Look.watched : const Color(0xCC000000),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(mark, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                ),
              ),
            if (loaded != null && loaded < 1)
              _Bar(value: loaded, color: Look.loaded)
            else if (watched > 0)
              _Bar(value: watched, color: Look.watched),
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.color});

  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: LinearProgressIndicator(value: value, minHeight: 4, color: color, backgroundColor: const Color(0x66FFFFFF)),
  );
}
