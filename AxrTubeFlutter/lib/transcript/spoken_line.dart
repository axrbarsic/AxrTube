import 'package:flutter/material.dart';

import '../look/look.dart';
import 'spoken_transcript.dart';

/// Фраза, в которой звучащее слово лежит на яркой плашке, сказанное светлое, а будущее приглушено.
/// Начертание не меняется, поэтому строки не прыгают от слова к слову.
class SpokenLineText extends StatelessWidget {
  const SpokenLineText({required this.line, required this.isPast, this.word, super.key});

  final SpokenLine line;
  final bool isPast;

  /// Звучащее слово; `null` у всех фраз, кроме текущей.
  final int? word;

  static const _style = TextStyle(fontSize: 20, height: 1.4, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), now = word;
    final text = line.words.map((word) => word.text).join(' ');
    if (now == null || now < 0) {
      final color = isPast ? look.secondary.withValues(alpha: 0.55) : look.secondary;
      return Text(text, style: _style.copyWith(color: color));
    }
    final before = line.words.take(now).fold(0, (sum, word) => sum + word.text.length + 1);
    final after = before + line.words[now].text.length;
    final span = TextSpan(
      style: DefaultTextStyle.of(context).style.merge(_style),
      children: [
        TextSpan(
          text: text.substring(0, before),
          style: TextStyle(color: look.primary),
        ),
        TextSpan(
          text: text.substring(before, after),
          style: TextStyle(color: look.chipSelectedText),
        ),
        TextSpan(
          text: text.substring(after),
          style: TextStyle(color: look.secondary),
        ),
      ],
    );
    return CustomPaint(
      painter: _Plate(
        span,
        TextSelection(baseOffset: before, extentOffset: after),
        look.accent,
        MediaQuery.textScalerOf(context),
      ),
      child: Text.rich(span),
    );
  }
}

/// Плашка под звучащим словом.
class _Plate extends CustomPainter {
  const _Plate(this.text, this.word, this.color, this.scaler);

  final TextSpan text;
  final TextSelection word;
  final Color color;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final layout = TextPainter(text: text, textDirection: TextDirection.ltr, textScaler: scaler)
      ..layout(maxWidth: size.width);
    for (final box in layout.getBoxesForSelection(word)) {
      final area = box.toRect();
      canvas.drawRRect(
        RRect.fromLTRBR(area.left - 2.5, area.top - 1, area.right + 2.5, area.bottom + 1, const Radius.circular(6)),
        Paint()..color = color,
      );
    }
    layout.dispose();
  }

  @override
  bool shouldRepaint(_Plate old) => old.word != word || old.color != color || old.text != text;
}
