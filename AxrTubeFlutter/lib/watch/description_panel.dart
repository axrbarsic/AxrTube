import 'dart:async';

import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../feed/wording.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../transcript/transcript_screen.dart';
import 'comments_sheet.dart';
import 'linked_text.dart';
import 'watch_model.dart';
import 'watch_page.dart';

/// Описание: показатели, текст со ссылками и метками времени, главы, стенограмма и канал.
class DescriptionPanel extends StatelessWidget {
  const DescriptionPanel({required this.model, required this.onClose, super.key});

  final WatchModel model;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Material(
    color: Look.of(context).background,
    child: ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final video = model.video, page = Scope.of(context).playback.page, look = Look.of(context);
        if (video == null) return const SizedBox.shrink();
        final text = page?.description ?? '', views = page?.views ?? video.views;
        return Column(
          children: [
            PanelHeader(title: 'Описание', onClose: onClose),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewPaddingOf(context).bottom),
                children: [
                  Text(video.title, style: const TextStyle(fontSize: 18, height: 1.2, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      _stat(look, page?.likes ?? '—', 'Отметки «Нравится»'),
                      _stat(look, views == null ? '—' : Wording.compact(views), 'Просмотры'),
                      _stat(look, Wording.published(video.published ?? page?.published ?? '—'), 'Дата'),
                    ],
                  ),
                  const SizedBox(height: 18),
                  if (text.isEmpty)
                    Text('Описания нет', style: TextStyle(fontSize: 17, color: look.secondary))
                  else
                    LinkedText(text),
                  if (page != null && page.chapters.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _Chapters(page.chapters),
                  ],
                  const SizedBox(height: 18),
                  _transcript(context),
                  const SizedBox(height: 18),
                  _channel(context, page),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _stat(Look look, String value, String caption) => Expanded(
    child: Column(
      spacing: 2,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, maxLines: 1, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(caption, maxLines: 1, style: TextStyle(fontSize: 12, color: look.secondary)),
        ),
      ],
    ),
  );

  Widget _transcript(BuildContext context) {
    final look = Look.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        const Text('Текст видео', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        Text('Полная стенограмма с копированием.', style: TextStyle(fontSize: 13, color: look.secondary)),
        Press(
          squeezes: false,
          onTap: () => openTranscript(context, model.video!),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              border: Border.all(color: look.divider),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Text('Показать текст видео', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        ),
      ],
    );
  }

  Widget _channel(BuildContext context, WatchPage? page) {
    final look = Look.of(context), id = model.channelId;
    return Press(
      squeezes: false,
      onTap: id == null ? null : () => openChannel(context, id, model.channel),
      child: Row(
        spacing: 12,
        children: [
          Avatar(title: model.channel, size: 44, link: page?.picture ?? Scope.of(context).avatars[id]),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(model.channel, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                if (page?.subscribers case final count?)
                  Text(count, style: TextStyle(fontSize: 12, color: look.secondary)),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: look.secondary),
        ],
      ),
    );
  }
}

class _Chapters extends StatelessWidget {
  const _Chapters(this.chapters);

  final List<Chapter> chapters;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), playback = Scope.of(context).playback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        const Text('Главы', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        SizedBox(
          height: 78,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: chapters.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, index) => Press(
              squeezes: false,
              touch: Touch.act,
              onTap: () => unawaited(playback.player.seek(chapters[index].start)),
              child: Container(
                width: 160,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(10)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 4,
                  children: [
                    Text(
                      chapters[index].title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w500),
                    ),
                    Text(Wording.clock(chapters[index].start), style: TextStyle(fontSize: 12, color: look.accent)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
