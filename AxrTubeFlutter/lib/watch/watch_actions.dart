import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../channel/channel.dart';
import '../look/dialogs.dart';
import '../look/glow.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../transcript/transcript_screen.dart';
import 'share_video.dart';
import 'watch_model.dart';

/// Действия под роликом: пять равных кнопок во всю ширину, всё видно без прокрутки.
class WatchActions extends StatelessWidget {
  const WatchActions({required this.model, this.isTight = false, super.key});

  final WatchModel model;
  final bool isTight;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), video = model.video!, rating = model.rating;
    final isBright = services.settings.brightEffects;
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, isTight ? 8 : 12),
      child: Row(
        spacing: 6,
        children: [
          _button(
            rating == Rating.like ? Icons.thumb_up : Icons.thumb_up_outlined,
            services.playback.page?.likes ?? 'Нравится',
            () => unawaited(model.rate(Rating.like)),
            label: 'Нравится',
            isOn: rating == Rating.like,
            glow: isBright ? Glow.white : null,
          ),
          _button(
            rating == Rating.dislike ? Icons.thumb_down : Icons.thumb_down_outlined,
            'Не нравится',
            () => unawaited(model.rate(Rating.dislike)),
            isOn: rating == Rating.dislike,
            glow: isBright ? Glow.white : null,
          ),
          _button(Icons.ios_share, 'Поделиться', () => unawaited(shareVideo(services, video))),
          if (!services.isDesk)
            Expanded(
              child: GlowFlash(
                tint: Glow.blue,
                isOn: isBright,
                child: Row(children: [_save(context, services)]),
              ),
            ),
          _button(Icons.format_quote, 'Текст', () => openTranscript(context, video), label: 'Текст видео'),
        ],
      ),
    );
  }

  Widget _save(BuildContext context, Services services) {
    final video = model.video!;
    return switch (model.saved) {
      null => _button(
        Icons.bookmark_outline,
        'Сохранить',
        () => unawaited(services.saves.save(video)),
        onHold: () => unawaited(_askForSound(context)),
      ),
      1 => _button(Icons.bookmark, 'Сохранено', () => unawaited(_askToRemove(context, isReady: true)), isOn: true),
      final part => Expanded(
        child: Press(
          label: part >= 0.01 ? 'Сохранено ${(part * 100).floor()} процентов, ещё не готово' : 'Сохранение в очереди',
          touch: Touch.act,
          onTap: () => unawaited(_askToRemove(context, isReady: false)),
          child: _Label(
            title: part >= 0.01 ? '${(part * 100).floor()}%' : 'В очереди',
            icon: SizedBox.square(
              dimension: 17,
              child: CircularProgressIndicator(
                value: part.clamp(0, 0.99),
                strokeWidth: 2.5,
                strokeCap: StrokeCap.round,
                color: Look.cached,
                backgroundColor: Look.of(context).divider,
              ),
            ),
          ),
        ),
      ),
    };
  }

  /// Долгое нажатие предлагает сохранить только звук.
  Future<void> _askForSound(BuildContext context) async {
    final services = Scope.of(context), video = model.video!;
    Touch.act();
    final isWanted = await askBelow<bool>(context, title: video.title, choices: [('Сохранить только звук', true)]);
    if (isWanted ?? false) await services.saves.save(video, isSoundOnly: true);
  }

  Future<void> _askToRemove(BuildContext context, {required bool isReady}) async {
    final services = Scope.of(context), id = model.video!.id;
    final isSure = await askBelow<bool>(
      context,
      title: isReady ? 'Удалить из сохранённого?' : 'Отменить сохранение?',
      choices: [(isReady ? 'Удалить' : 'Отменить сохранение', true)],
      cancel: 'Оставить',
    );
    if (!(isSure ?? false)) return;
    services.toasts.show('Удалено из сохранённого');
    await services.saves.remove(id);
  }

  Widget _button(
    IconData icon,
    String title,
    VoidCallback action, {
    VoidCallback? onHold,
    String? label,
    bool isOn = false,
    Color? glow,
  }) => Expanded(
    child: GlowFlash(
      tint: glow ?? Glow.white,
      isOn: glow != null,
      child: Press(
        label: label,
        touch: Touch.act,
        onTap: action,
        onLongPress: onHold,
        child: _Label(title: title, isOn: isOn, iconData: icon),
      ),
    ),
  );
}

/// Значок над подписью. Подпись сжимается, а не обрезается, если экран узкий.
class _Label extends StatelessWidget {
  const _Label({required this.title, this.icon, this.iconData, this.isOn = false});

  final String title;
  final Widget? icon;
  final IconData? iconData;
  final bool isOn;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), color = isOn ? look.accent : look.primary;
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(12)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 4,
        children: [
          SizedBox(
            height: 20,
            child: Center(child: icon ?? Icon(iconData, size: 21.6, color: color)),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              title,
              maxLines: 1,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
