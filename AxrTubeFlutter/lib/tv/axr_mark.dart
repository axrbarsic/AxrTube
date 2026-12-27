import 'package:flutter/widgets.dart';

/// Знак AXR Link: экран с усиками и буквами AXR. У AirPlay снизу треугольник, здесь сверху антенна:
/// рядом их не спутать. Пока ролик на телевизоре, экран залит красным.
class AxrMark extends StatelessWidget {
  const AxrMark({required this.color, this.isOn = false, this.height = 25, super.key});

  final Color color;
  final bool isOn;
  final double height;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(height * _MarkPainter.sheet.width / _MarkPainter.sheet.height, height),
    painter: _MarkPainter(color, isOn: isOn),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color, {required this.isOn});

  final Color color;
  final bool isOn;

  /// Лист, на котором знак нарисован; под нужный размер он растягивается целиком.
  static const sheet = Size(32, 27);
  static const _red = Color(0xFFFF0033), _white = Color(0xFFFFFFFF);
  static final _screen = RRect.fromLTRBR(1.2, 8, 30.8, 25.8, const Radius.circular(4.6));

  /// Усики сходятся на экране, на концах шарики.
  static const _root = Offset(16, 8), _left = Offset(9.6, 1.9), _right = Offset(22.4, 1.9);

  static final _letters = Path()
    // A
    ..moveTo(4.9, 21.4)
    ..lineTo(7.8, 12.4)
    ..lineTo(10.7, 21.4)
    ..moveTo(6, 18.6)
    ..lineTo(9.6, 18.6)
    // X
    ..moveTo(13.5, 12.4)
    ..lineTo(18.7, 21.4)
    ..moveTo(18.7, 12.4)
    ..lineTo(13.5, 21.4)
    // R
    ..moveTo(21.6, 21.4)
    ..lineTo(21.6, 12.4)
    ..lineTo(24.4, 12.4)
    ..arcToPoint(const Offset(24.4, 17.5), radius: const Radius.circular(2.55))
    ..lineTo(21.6, 17.5)
    ..moveTo(24.2, 17.5)
    ..lineTo(27, 21.4);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / sheet.width, size.height / sheet.height);
    final body = isOn ? _red : color;
    final line = Paint()
      ..color = body
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..drawLine(_root, _left, line)
      ..drawLine(_root, _right, line)
      ..drawCircle(_left, 1.7, Paint()..color = body)
      ..drawCircle(_right, 1.7, Paint()..color = body);
    if (isOn) canvas.drawRRect(_screen, Paint()..color = body);
    canvas
      ..drawRRect(_screen, line)
      ..drawPath(_letters, line..color = isOn ? _white : color);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color || old.isOn != isOn;
}
