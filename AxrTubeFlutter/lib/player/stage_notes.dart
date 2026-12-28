import 'dart:async';

import 'package:flutter/material.dart';

import '../account/sign_in_screen.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../look/touch.dart';
import 'playback.dart';

/// Крутилка, пока ролик открывается.
class LoadingNote extends StatelessWidget {
  const LoadingNote({this.text, this.part, super.key});

  /// Пояснение, если ролик открывается долго.
  final String? text;

  /// Сколько уже готово, если это известно: кольцо заполняется, пока крутится.
  final double? part;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          SizedBox.square(
            dimension: 36,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (part case final part?)
                  CircularProgressIndicator(
                    value: part,
                    color: Look.cached,
                    strokeWidth: 6,
                    strokeCap: StrokeCap.round,
                  ),
                const CircularProgressIndicator(color: Colors.white, strokeWidth: 3, semanticsLabel: 'Загрузка'),
              ],
            ),
          ),
          if (text case final text?)
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: Color(0xE6FFFFFF),
                shadows: [Shadow(blurRadius: 6)],
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    ),
  );
}

/// Пока палец на экране, ролик идёт вдвое быстрее.
class HurryBadge extends StatelessWidget {
  const HurryBadge({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: Alignment.topCenter,
      child: Container(
        margin: const EdgeInsets.only(top: 24),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 14),
        decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(20)),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Icon(Icons.fast_forward, size: 18, color: Colors.white),
            Text(
              '2×',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Почему ролик не играет и что с этим можно сделать.
class ProblemNote extends StatelessWidget {
  const ProblemNote({required this.playback, super.key});

  final Playback playback;

  @override
  Widget build(BuildContext context) {
    final needsAccount = playback.needsSignIn;
    return Center(
      child: Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: const Color(0xBF000000), borderRadius: BorderRadius.circular(10)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                const Icon(Icons.warning_rounded, color: Color(0xFFFFCC00)),
                Flexible(
                  child: Text(
                    playback.problem ?? '',
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, color: Colors.white),
                  ),
                ),
              ],
            ),
            if (!playback.isBlocked)
              Press(
                squeezes: false,
                touch: needsAccount ? Touch.act : Touch.warning,
                onTap: () => needsAccount ? openSignIn(context) : unawaited(playback.retry()),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                  child: Text(
                    needsAccount ? 'Войти' : 'Попробовать снова',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.black),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Кнопка для вставок, которые пропускаются только по просьбе.
class SponsorOffer extends StatelessWidget {
  const SponsorOffer({required this.playback, super.key});

  final Playback playback;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playback.sponsors,
    builder: (_, _) {
      final offer = playback.sponsors.offer;
      if (offer == null) return const SizedBox.shrink();
      final color = Color(offer.kind.color);
      return Align(
        alignment: Alignment.bottomRight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Press(
            touch: Touch.act,
            onTap: playback.skipOffer,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 14),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(18)),
              child: Text(
                'Пропустить: ${offer.kind.title.toLowerCase()}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: color.computeLuminance() > 0.4 ? Colors.black : Colors.white,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Обложка вместо картинки, когда играет только звук.
class SoundCover extends StatelessWidget {
  const SoundCover({required this.playback, super.key});

  final Playback playback;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Picture(
              playback.current?.covers ?? const [],
              isCover: true,
              placeholder: const Icon(Icons.music_note, size: 48, color: Color(0x99FFFFFF)),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Пилюля поверх обложки: одним касанием вернуть картинку.
class PicturePill extends StatelessWidget {
  const PicturePill({required this.onTap, this.text = 'Только звук · Включить видео', super.key});

  final String text;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Press(
    squeezes: false,
    touch: Touch.act,
    onTap: onTap,
    child: Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(16)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          const Icon(Icons.headphones, size: 16, color: Colors.white),
          Text(
            text,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
          ),
        ],
      ),
    ),
  );
}

/// Субтитры поверх видео.
class CaptionLine extends StatelessWidget {
  const CaptionLine(this.text, {required this.isRaised, super.key});

  final String text;

  /// Над полосой перемотки, когда она видна.
  final bool isRaised;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        margin: EdgeInsets.fromLTRB(24, 0, 24, isRaised ? 130 : 24),
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
        decoration: BoxDecoration(color: const Color(0xC7000000), borderRadius: BorderRadius.circular(5)),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Colors.white),
        ),
      ),
    ),
  );
}

/// Подсказка о перемотке касаниями: «20 с »».
class SeekHint extends StatelessWidget {
  const SeekHint(this.seconds, {super.key});

  final int seconds;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: seconds > 0 ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 28),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
        decoration: BoxDecoration(color: const Color(0xBF000000), borderRadius: BorderRadius.circular(20)),
        child: Text(
          seconds > 0 ? '$seconds с »' : '« ${-seconds} с',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white),
        ),
      ),
    ),
  );
}

/// Цвет дорожки полосы: на тёмном видео белёсая, в боевом режиме — из темы.
Color seekTrack(BuildContext context, {required bool isCombat}) =>
    isCombat ? Look.of(context).divider : const Color(0x66FFFFFF);
