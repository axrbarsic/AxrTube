import 'package:flutter/material.dart';

import '../look/look.dart';
import '../look/pictures.dart';

/// Обложка слева уходит в фон темы, чтобы текст читался, справа проступает.
class CombatCover extends StatelessWidget {
  const CombatCover({required this.links, super.key});

  final List<Uri> links;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: CustomPaint(
          foregroundPainter: CombatVeil(
            look.background,
            isDeep: look.hasGreenCovers,
            isLit: identical(look, Look.frame),
          ),
          child: Picture(links, isCover: true, placeholder: const SizedBox.expand()),
        ),
      ),
    );
  }
}

/// Вся дымка над обложкой за два прохода: слои одного цвета складываются в один заранее.
class CombatVeil extends CustomPainter {
  const CombatVeil(this.color, {required this.isDeep, this.isLit = false});

  final Color color;

  /// Зелёное на зелёном: без лишней темноты буквы сливаются с картинкой.
  final bool isDeep;

  /// На белом экране сплошная темнота тяжела: картинка справа почти открыта.
  final bool isLit;

  static const _extra = 0.27;

  /// Дымка [opacity], поверх которой легла ещё одна.
  double depth(double opacity) => isDeep ? 1 - (1 - opacity) * (1 - _extra) : opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    Color veil(double opacity) => color.withValues(alpha: opacity);
    final all = Offset.zero & size;
    final across = LinearGradient(
      colors: [
        for (final opacity in isLit ? const [0.78, 0.52, 0.14] : const [0.86, 0.68, 0.34]) veil(depth(opacity)),
      ],
      stops: const [0, 0.45, 1],
    );
    canvas.drawRect(all, Paint()..shader = across.createShader(all));
    // Под длительностью темнее: она стоит на самой яркой части картинки.
    final low = Rect.fromLTRB(0, size.height * 0.3, size.width, size.height);
    final down = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [veil(0), veil(0.62)]);
    canvas.drawRect(low, Paint()..shader = down.createShader(low));
  }

  @override
  bool shouldRepaint(CombatVeil old) => old.color != color || old.isDeep != isDeep || old.isLit != isLit;
}
