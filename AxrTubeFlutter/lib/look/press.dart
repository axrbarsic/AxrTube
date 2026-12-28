import 'package:flutter/widgets.dart';

import 'touch.dart';

/// Касание с лёгким сжатием, как у карточек на iPhone.
class Press extends StatefulWidget {
  const Press({
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.label,
    this.squeezes = true,
    this.touch = Touch.open,
    super.key,
  });

  final VoidCallback? onTap, onLongPress;

  /// Что произнесёт экранный диктор.
  final String? label;

  /// Мелкие кнопки не сжимаются.
  final bool squeezes;

  /// Чем телефон отзовётся на касание.
  final Touch touch;
  final Widget child;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _isDown = false;

  void _set({required bool isDown}) {
    if (_isDown != isDown) setState(() => _isDown = isDown);
  }

  void _tap() {
    widget.touch();
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final isDown = _isDown && widget.squeezes;
    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        cursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap == null ? null : _tap,
          onLongPress: widget.onLongPress,
          onTapDown: (_) => _set(isDown: true),
          onTapUp: (_) => _set(isDown: false),
          onTapCancel: () => _set(isDown: false),
          child: AnimatedScale(
            scale: isDown ? 0.97 : 1,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutBack,
            child: AnimatedOpacity(
              opacity: isDown ? 0.85 : 1,
              duration: const Duration(milliseconds: 120),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Кнопка-значок 44 на 44.
class IconPress extends StatelessWidget {
  const IconPress(
    this.icon, {
    required this.label,
    required this.onTap,
    required this.color,
    this.size = 22,
    this.side = 44,
    this.touch = Touch.open,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final double size, side;
  final Touch touch;

  @override
  Widget build(BuildContext context) => Press(
    onTap: onTap,
    label: label,
    squeezes: false,
    touch: touch,
    child: SizedBox.square(
      dimension: side,
      child: Icon(icon, size: size, color: color),
    ),
  );
}
