import 'package:flutter/material.dart';

import '../app/services.dart';
import '../tv/axr_mark.dart';
import 'dub.dart';
import 'ears.dart';

/// Знак в углу видео: звучит наш перевод. Горит всё время, пока он включён, и ярче, когда голос говорит.
/// Пока голос только готовится, рядом написано, чего он ждёт.
class DubNote extends StatelessWidget {
  const DubNote({this.isLowered = false, super.key});

  /// Под верхним рядом кнопок, пока он виден.
  final bool isLowered;

  static String? textOf(Dub dub) => switch (dub.stage) {
    DubStage.fetching when dub.ears?.part != null => 'Качаю распознавание ${_percent(dub.ears?.part)}',
    DubStage.fetching => 'Качаю переводчик ${_percent(dub.interpreter?.part)}',
    DubStage.hearing => switch (dub.ears) {
      Ears(:final part?) => 'Качаю распознавание ${_percent(part)}',
      Ears(:final taken?) => 'Беру звук ${_percent(taken)}',
      _ => 'Слушаю ролик…',
    },
    DubStage.preparing => 'Сейчас заговорит…',
    DubStage.speaking || DubStage.slow => 'По-русски',
    _ => null,
  };

  static String _percent(double? part) => '${((part ?? 0) * 100).floor()}%';

  @override
  Widget build(BuildContext context) {
    final dub = Scope.of(context).dub;
    if (dub == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: Listenable.merge([dub, dub.talks, ?dub.interpreter, ?dub.ears]),
        builder: (_, _) => switch (textOf(dub)) {
          final text? => Align(
            alignment: Alignment.topLeft,
            child: SafeArea(
              top: false,
              right: false,
              bottom: false,
              child: AnimatedPadding(
                duration: const Duration(milliseconds: 200),
                padding: EdgeInsets.fromLTRB(10, isLowered ? 54 : 10, 10, 10),
                child: DubBadge(
                  text: text,
                  isOn: dub.stage == DubStage.speaking || dub.stage == DubStage.slow,
                  isTalking: dub.talks.value,
                ),
              ),
            ),
          ),
          null => const SizedBox.shrink(),
        },
      ),
    );
  }
}

/// Сам знак: красный, как логотип, и белые буквы прямо на видео, без рамки и подложки. Пока голос говорит, он ярче:
/// меняется только в начале и в конце фразы, постоянной анимации нет.
class DubBadge extends StatelessWidget {
  const DubBadge({required this.text, required this.isOn, required this.isTalking, this.zoom = 1, super.key});

  final String text;
  final bool isOn, isTalking;

  /// На телевизор смотрят с дивана: там знак крупнее.
  final double zoom;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    duration: const Duration(milliseconds: 250),
    opacity: isOn && !isTalking ? 0.75 : 1,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 7 * zoom,
      children: [
        AxrMark(color: Colors.white, isOn: true, height: 17 * zoom),
        Text(
          text,
          style: TextStyle(
            fontSize: 14 * zoom,
            fontWeight: FontWeight.w600,
            color: Colors.white,
            fontFeatures: const [FontFeature.tabularFigures()],
            // Тонкая тень: на светлом кадре белые буквы без неё пропадут.
            shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 4, offset: Offset(0, 1))],
          ),
        ),
      ],
    ),
  );
}
