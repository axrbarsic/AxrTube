import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import 'axr_mark.dart';

/// Большой знак AXR, от усиков которого расходятся волны: телевизор ждёт телефон.
class AxrSignal extends StatefulWidget {
  const AxrSignal({this.height = 190, super.key});

  final double height;

  @override
  State<AxrSignal> createState() => _AxrSignalState();
}

class _AxrSignalState extends State<AxrSignal> with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) return _wave.stop();
    if (!_wave.isAnimating) unawaited(_wave.repeat());
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    // Волны выходят за знак вверх и в стороны.
    padding: EdgeInsets.fromLTRB(widget.height * 0.2, widget.height * 0.35, widget.height * 0.2, 0),
    child: Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(child: CustomPaint(painter: _WavePainter(_wave))),
        ),
        AxrMark(color: const Color(0xFFFFFFFF), isOn: true, height: widget.height),
      ],
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.wave) : super(repaint: wave);

  final Animation<double> wave;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.height / AxrMark.sheet.height;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = unit * 1.1;
    for (final (tip, middle) in const [(AxrMark.left, -pi * 0.75), (AxrMark.right, -pi * 0.25)]) {
      for (var one = 0; one < 3; one++) {
        final age = (wave.value + one / 3) % 1;
        paint.color = AxrMark.red.withValues(alpha: sin(age * pi) * 0.9);
        canvas.drawArc(
          Rect.fromCircle(center: tip * unit, radius: unit * (3 + age * 7)),
          middle - 0.6,
          1.2,
          false,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.wave != wave;
}

/// Имя рядом со знаком: шапка экранов телевизора.
class AxrTitle extends StatelessWidget {
  const AxrTitle({super.key});

  @override
  Widget build(BuildContext context) => const Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 14,
    children: [
      AxrMark(color: Color(0xFFFFFFFF), isOn: true, height: 38),
      Text(
        'AXR Link',
        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: Color(0xFFFFFFFF)),
      ),
    ],
  );
}
