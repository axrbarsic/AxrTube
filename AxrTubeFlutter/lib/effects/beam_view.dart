import 'dart:async';

import 'package:flutter/widgets.dart';

import '../look/look.dart';

/// Что рисовать: луч целиком, одни столбики громкости или одну волну.
enum BeamParts { all, columns, wave }

/// «Луч»: сетка, столбики громкости за две секунды и живая волна поверх них.
class BeamView extends StatefulWidget {
  const BeamView({required this.sound, required this.isPlaying, this.parts = BeamParts.all, super.key});

  /// Столбики громкости, а сразу за ними точки волны.
  final Stream<List<double>> sound;
  final bool isPlaying;
  final BeamParts parts;

  static const bars = 56;

  @override
  State<BeamView> createState() => _BeamViewState();
}

class _BeamViewState extends State<BeamView> {
  final _heard = ValueNotifier(const <double>[]);
  StreamSubscription<List<double>>? _hearing;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(BeamView old) {
    super.didUpdateWidget(old);
    _listen();
  }

  void _listen() {
    if (widget.isPlaying) {
      _hearing ??= widget.sound.listen((sound) => _heard.value = sound);
    } else {
      unawaited(_hearing?.cancel());
      _hearing = null;
    }
  }

  @override
  void dispose() {
    unawaited(_hearing?.cancel());
    _heard.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _BeamPainter(_heard, Look.of(context).accent, widget.parts, strength: widget.isPlaying ? 1 : 0.45),
    ),
  );
}

class _BeamPainter extends CustomPainter {
  _BeamPainter(this.heard, this.ink, this.parts, {required this.strength}) : super(repaint: heard);

  final ValueNotifier<List<double>> heard;
  final Color ink;
  final BeamParts parts;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (parts == BeamParts.all) _grid(canvas, size);
    final sound = heard.value, middle = size.height / 2;
    if (sound.length <= BeamView.bars + 1) {
      // Тишина или звук ещё не разобран: ровный луч.
      final line = Rect.fromCenter(center: size.center(Offset.zero), width: size.width, height: 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(line, const Radius.circular(1)),
        Paint()..color = ink.withValues(alpha: 0.6),
      );
      return;
    }
    if (parts != BeamParts.wave) _columns(canvas, size, sound, middle);
    if (parts != BeamParts.columns) _wave(canvas, size, sound, middle);
  }

  void _columns(Canvas canvas, Size size, List<double> sound, double middle) {
    final step = size.width / BeamView.bars, columns = Path();
    for (var index = 0; index < BeamView.bars; index++) {
      if (sound[index] <= 0) continue;
      final height = (sound[index] * size.height * 0.86).clamp(2.0, size.height);
      final place = Rect.fromLTWH(index * step + 1, middle - height / 2, (step - 2).clamp(1.0, step), height);
      columns.addRRect(RRect.fromRectAndRadius(place, const Radius.circular(2)));
    }
    canvas.drawPath(columns, Paint()..color = ink.withValues(alpha: (parts == BeamParts.all ? 0.24 : 0.8) * strength));
  }

  void _wave(Canvas canvas, Size size, List<double> sound, double middle) {
    final beam = Path(), last = sound.length - BeamView.bars - 1;
    for (var index = 0; index <= last; index++) {
      final x = size.width * index / last, y = middle - sound[BeamView.bars + index] * size.height * 0.44;
      index == 0 ? beam.moveTo(x, y) : beam.lineTo(x, y);
    }
    // Свечение луча двумя широкими линиями: размытие на каждом кадре грело бы телефон.
    for (final (width, light) in const [(9.0, 0.14), (5.0, 0.28), (2.2, 1.0)]) {
      final brush = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = width
        ..color = ink.withValues(alpha: light * strength);
      canvas.drawPath(beam, brush);
    }
  }

  void _grid(Canvas canvas, Size size) {
    final brush = Paint()
      ..strokeWidth = 0.5
      ..color = ink.withValues(alpha: 0.14);
    for (var column = 1; column < 10; column++) {
      final x = size.width * column / 10;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), brush);
    }
    for (var row = 1; row < 4; row++) {
      final y = size.height * row / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), brush);
    }
  }

  @override
  bool shouldRepaint(_BeamPainter old) => old.ink != ink || old.parts != parts || old.strength != strength;
}
