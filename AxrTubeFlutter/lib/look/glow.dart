import 'dart:math';

import 'package:flutter/widgets.dart';

import 'look.dart';

/// «Яркие эффекты»: вспышка под пальцем, на полосе и вокруг бегунка.
/// На iPhone она ярче белого, здесь — предел яркости обычного экрана.
abstract final class Glow {
  static const white = Color(0xFFFFFFFF), red = Color(0xFFFF291F), blue = Color(0xFF3DA6FF);
  static const _mint = Color(0xFF30FF6E);

  static const rise = 0.045, peak = 0.105, fade = 0.72, length = Duration(milliseconds: 825);

  static Color tint(Look look, Color color) => look.isMatrix ? _mint : color;

  /// Сила вспышки через столько секунд после касания.
  static double heat(double time, {bool isCalm = false}) {
    if (time <= 0) return 0;
    final pace = isCalm ? 0.58 : 1.0, top = isCalm ? 0.58 : 1.0;
    if (time < rise * pace) return _smooth(time / (rise * pace));
    if (time <= peak * pace) return top;
    if (time >= (peak + fade) * pace) return 0;
    return top * pow(max(1 - _smooth((time - peak * pace) / (fade * pace)), 0), 0.72);
  }

  static double _smooth(double raw) {
    final value = raw.clamp(0.0, 1.0);
    return value * value * value * (value * (value * 6 - 15) + 10);
  }
}

/// Вспышка поверх [child] при касании, а с [trigger] — ещё и когда он становится `true`.
class GlowFlash extends StatefulWidget {
  const GlowFlash({
    required this.tint,
    required this.isOn,
    required this.child,
    this.radius = 18,
    this.trigger,
    super.key,
  });

  final Color tint;
  final bool isOn;
  final double radius;
  final bool? trigger;
  final Widget child;

  @override
  State<GlowFlash> createState() => _GlowFlashState();
}

class _GlowFlashState extends State<GlowFlash> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, duration: Glow.length);

  @override
  void didUpdateWidget(GlowFlash old) {
    super.didUpdateWidget(old);
    if (old.trigger == false && widget.trigger == true) _flash();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  void _flash() {
    if (widget.isOn) _time.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: widget.trigger == null ? (_) => _flash() : null,
    child: CustomPaint(
      foregroundPainter: _GlowPainter(
        _time,
        Glow.tint(Look.of(context), widget.tint),
        widget.radius,
        isCalm: MediaQuery.disableAnimationsOf(context),
      ),
      child: widget.child,
    ),
  );
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.time, this.tint, this.radius, {required this.isCalm}) : super(repaint: time);

  final AnimationController time;
  final Color tint;
  final double radius;
  final bool isCalm;

  @override
  void paint(Canvas canvas, Size size) {
    if (!time.isAnimating) return;
    final heat = Glow.heat(time.value * Glow.length.inMicroseconds / 1e6, isCalm: isCalm);
    if (heat > 0) paintGlow(canvas, Offset.zero & size, tint, radius: radius, heat: heat);
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.tint != tint || old.radius != radius;
}

/// Светлая кромка и сияние из середины. Складывается с тем, что под ним.
void paintGlow(Canvas canvas, Rect place, Color tint, {required double radius, required double heat}) {
  if (place.isEmpty) return;
  final edge = RRect.fromRectAndRadius(place.deflate(1.5), Radius.circular(max(1, radius - 1.5)));
  Color light(double strength) => tint.withValues(alpha: strength * heat);
  canvas
    ..save()
    ..clipRRect(edge)
    ..drawRRect(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..blendMode = BlendMode.plus
        ..color = light(0.92),
    )
    ..drawRect(
      place,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          radius: 0.72 * place.longestSide / place.shortestSide,
          colors: [light(0.34), light(0.08), light(0)],
          stops: const [0, 0.45, 1],
        ).createShader(place),
    )
    ..restore();
}
