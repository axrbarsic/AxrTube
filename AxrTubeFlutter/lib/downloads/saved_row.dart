import 'dart:async';

import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../feed/marks.dart';
import '../feed/wording.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../player/seek_bar.dart';
import '../transcript/transcript_screen.dart';
import 'saved_list.dart';

/// Строка «Сохранённого». Касание включает только звук и оставляет в списке.
class SavedRow extends StatelessWidget {
  const SavedRow({required this.item, required this.onDelete, super.key});

  final SavedItem item;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), look = Look.of(context), video = item.video, playback = services.playback;
    final isPlaying = playback.current?.id == video.id;
    void listen() => unawaited(playback.listen(video));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Press(
                  onTap: listen,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      _Cover(item: item),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            Text(
                              video.title.isEmpty ? 'Ролик без названия' : video.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w500),
                            ),
                            Text(
                              video.channel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: look.secondary),
                            ),
                            if (isPlaying)
                              const Row(
                                spacing: 4,
                                children: [
                                  Icon(Icons.graphic_eq, size: 15, color: Look.brandRed),
                                  Text(
                                    'Сейчас играет',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Look.brandRed),
                                  ),
                                ],
                              )
                            else
                              Text(
                                item.status,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: look.secondary),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _menu(context, listen),
            ],
          ),
        ),
        if (isPlaying) const _NowPlayingStrip(),
      ],
    );
  }

  Widget _menu(BuildContext context, VoidCallback listen) {
    final services = Scope.of(context), look = Look.of(context), video = item.video;
    PopupMenuItem<VoidCallback> action(IconData icon, String title, VoidCallback run, {bool isDangerous = false}) {
      final color = isDangerous ? const Color(0xFFFF453A) : look.primary;
      return PopupMenuItem(
        value: run,
        child: Row(
          spacing: 14,
          children: [
            Expanded(
              child: Text(title, style: TextStyle(fontSize: 16, color: color)),
            ),
            Icon(icon, size: 21, color: color),
          ],
        ),
      );
    }

    return PopupMenuButton<VoidCallback>(
      tooltip: 'Действия',
      color: look.elevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      icon: Icon(Icons.more_vert, size: 20, color: look.primary),
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        action(Icons.headphones, 'Слушать', listen),
        action(Icons.smart_display_outlined, 'Смотреть видео', () {
          unawaited(services.playback.watch(video));
          openPlayer(context);
        }),
        action(Icons.format_quote, 'Текст видео', () => openTranscript(context, video)),
        action(Icons.ios_share, 'Поделиться', () => unawaited(services.device.share('${video.link}'))),
        if (item.part == null)
          action(Icons.arrow_circle_down, 'Скачать на телефон', () => unawaited(services.saves.downloadUsual(video))),
        action(Icons.delete_outline, 'Удалить из сохранённого', onDelete, isDangerous: true),
      ],
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.item});

  final SavedItem item;

  @override
  Widget build(BuildContext context) {
    final watched = Scope.of(context).playback.watched(item.video), part = item.part;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 160,
        height: 90,
        color: Look.of(context).placeholder,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Picture(item.video.covers, isCover: true),
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                margin: const EdgeInsets.all(4),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(color: const Color(0xBF000000), borderRadius: BorderRadius.circular(3)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 3,
                  children: [
                    if (part != null)
                      Icon(item.hasFilm ? Icons.movie_outlined : Icons.music_note, size: 12, color: Colors.white),
                    if (item.video.duration case final length?)
                      Text(
                        Wording.clock(length),
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white),
                      ),
                  ],
                ),
              ),
            ),
            if (watched != null)
              Align(
                alignment: Alignment.bottomCenter,
                child: WatchedBar(part: watched.fraction),
              ),
            if (part != null && part < 1)
              Align(
                alignment: Alignment.bottomLeft,
                child: Container(
                  height: 4,
                  color: const Color(0x59FFFFFF),
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: part,
                    child: const ColoredBox(color: Look.cached, child: SizedBox.expand()),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Полоска под играющей строкой: пауза и перемотка, не выходя из списка.
class _NowPlayingStrip extends StatelessWidget {
  const _NowPlayingStrip();

  @override
  Widget build(BuildContext context) {
    final playback = Scope.of(context).playback, look = Look.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(12)),
      child: ValueListenableBuilder(
        valueListenable: playback.state,
        builder: (context, state, _) => Row(
          spacing: 10,
          children: [
            Press(
              label: state.isEnded ? 'Повторить' : (state.isPlaying ? 'Пауза' : 'Воспроизвести'),
              onTap: playback.toggle,
              child: CircleAvatar(
                radius: 20,
                backgroundColor: look.chipSelected,
                child: Icon(
                  state.isEnded ? Icons.replay : (state.isPlaying ? Icons.pause : Icons.play_arrow),
                  size: 22,
                  color: look.chipSelectedText,
                ),
              ),
            ),
            Expanded(child: SeekBar(playback: playback, isInline: true)),
            Text(
              Wording.clock(state.position),
              style: TextStyle(fontSize: 12, color: look.secondary, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
      ),
    );
  }
}
