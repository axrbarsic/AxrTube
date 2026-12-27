import 'dart:io';

import 'package:flutter/material.dart';

import '../feed/wording.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import 'sound_library.dart';

/// Общий ход закачек: сколько готово, сколько ждёт и что сейчас происходит.
class DownloadOverview {
  const DownloadOverview({
    required this.ready,
    required this.waiting,
    required this.fraction,
    required this.isMoving,
    required this.status,
    this.isHushed = false,
    this.names,
  });

  /// `null`, когда всё уже скачано.
  static DownloadOverview? of(SoundLibrary library) {
    final waiting = library.waiting;
    if (waiting.isEmpty) return null;
    final ready = library.count, speed = library.speed, problems = library.problems.values.toSet();
    final done = ready + library.started, quiet = library.quietUntil;
    final names = library.helpers.names, helpers = library.helpers;
    final isTheirs = waiting.every((video) => library.isNews(video.id) && helpers.takes(video.id));
    final status = switch (problems) {
      _ when library.isMoving => 'Качается: ${library.running}${speed > 0 ? ' · ${Wording.bytes(speed)}/с' : ''}',
      _ when quiet != null => 'Пауза до ${Wording.hour(quiet)}, YouTube просит подождать',
      // Одна причина на всех: например, на телефоне кончилось место.
      _
          when problems.length == 1 &&
              (problems.single.startsWith('Мало места') || problems.single.startsWith('Видео ждёт')) =>
        problems.single,
      _ when problems.isNotEmpty => 'Не скачивается: ${library.problems.length}. Попробую ещё раз',
      _ when isTheirs => 'Остальное качает $names, заберу готовое',
      _ => 'Ждёт очереди',
    };
    return DownloadOverview(
      ready: ready,
      waiting: waiting.length,
      fraction: done / (ready + waiting.length),
      isMoving: library.isMoving,
      status: status,
      isHushed: quiet != null && !library.isMoving,
      names: names,
    );
  }

  final int ready, waiting;
  final double fraction;
  final bool isMoving;

  /// Ждём, потому что так просил YouTube.
  final bool isHushed;
  final String status;

  /// Соседние телефоны.
  final String? names;

  int get total => ready + waiting;
}

/// Тонкая синяя полоса над вкладками: видна отовсюду, пока что-то качается.
class DownloadLine extends StatelessWidget {
  const DownloadLine({required this.library, super.key});

  static const height = 3.0;

  final SoundLibrary library;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: library.ticks, builder: (context, _) => _line(context));

  Widget _line(BuildContext context) {
    final overview = DownloadOverview.of(library);
    if (overview == null) return const SizedBox(height: height);
    // Своя картинка: из-за полосы не перерисовываются соседи.
    return RepaintBoundary(
      child: Opacity(
        opacity: overview.isMoving ? 1 : 0.45,
        child: ColoredBox(
          color: Look.of(context).track,
          child: SizedBox(
            height: height,
            child: AnimatedFractionallySizedBox(
              alignment: Alignment.centerLeft,
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOut,
              widthFactor: overview.fraction.clamp(0.02, 1),
              child: const ColoredBox(color: Look.cached),
            ),
          ),
        ),
      ),
    );
  }
}

/// Сколько роликов ещё не докачано: число на значке вкладки.
class DownloadCount extends StatelessWidget {
  const DownloadCount({required this.library, super.key});

  final SoundLibrary library;

  @override
  Widget build(BuildContext context) {
    final count = library.waiting.length;
    if (count == 0) return const SizedBox.shrink();
    return Semantics(
      label: 'Осталось скачать: $count',
      excludeSemantics: true,
      child: Container(
        height: 17,
        constraints: const BoxConstraints(minWidth: 17),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: Look.cached, borderRadius: BorderRadius.circular(9)),
        child: Text(
          '$count',
          style: const TextStyle(fontSize: 11, height: 1, fontWeight: FontWeight.bold, color: Colors.black),
        ),
      ),
    );
  }
}

/// Строка с подробностями вверху списка скачанного.
class DownloadStatusRow extends StatelessWidget {
  const DownloadStatusRow({required this.library, super.key});

  final SoundLibrary library;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: library.ticks, builder: (context, _) => _row(context));

  Widget _row(BuildContext context) {
    final overview = DownloadOverview.of(library), look = Look.of(context);
    if (overview == null) return const SizedBox.shrink();
    const bold = TextStyle(fontSize: 15, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            spacing: 8,
            children: [
              Icon(
                overview.isMoving ? Icons.arrow_circle_down : Icons.pause_circle_outline,
                size: 19,
                color: Look.cached,
              ),
              Expanded(
                child: Text(overview.status, style: bold.copyWith(color: Look.cached)),
              ),
              Text('${overview.ready} из ${overview.total}', style: bold.copyWith(color: look.primary)),
            ],
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: overview.fraction,
              minHeight: 4,
              color: Look.cached,
              backgroundColor: look.track,
            ),
          ),
          if (overview.names case final names?)
            Text(
              'Рядом $names: делим загрузку и берём друг у друга готовое.',
              style: TextStyle(fontSize: 13, height: 18 / 13, color: look.primary),
            ),
          if (!overview.isMoving)
            Press(
              touch: Touch.act,
              onTap: () => library.retry(isAsked: true),
              squeezes: false,
              child: Container(
                height: 44,
                decoration: BoxDecoration(color: Look.cached, borderRadius: BorderRadius.circular(22)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 6,
                  children: [
                    const Icon(Icons.vertical_align_bottom, size: 19, color: Colors.black),
                    Text(
                      overview.isHushed ? 'Проверить сейчас' : 'Докачать всё',
                      style: bold.copyWith(color: Colors.black),
                    ),
                  ],
                ),
              ),
            ),
          Text(
            overview.isHushed
                ? 'YouTube принял частые запросы за робота. Он считает вместе все телефоны в одной сети. Загрузка '
                      'продолжится сама, кнопка проверит один ролик раньше.'
                : overview.isMoving
                ? (Platform.isIOS
                      ? 'Свёрнутому приложению iPhone даёт докачивать около полминуты, остальное продолжится здесь.'
                      : 'Приложение можно свернуть: ход загрузки виден в уведомлении.')
                : (Platform.isIOS
                      ? 'Не закрывайте приложение, пока ролики докачиваются.'
                      : 'Загрузка продолжится, даже если свернуть приложение.'),
            style: TextStyle(fontSize: 13, height: 18 / 13, color: look.secondary),
          ),
        ],
      ),
    );
  }
}
