import 'dart:async';

import 'package:flutter/widgets.dart';

/// Карточка считается увиденной, когда почти вся побыла на экране пару секунд.
class SeenAfterPause extends StatefulWidget {
  const SeenAfterPause({required this.isTracking, required this.onSeen, required this.child, super.key});

  final bool Function() isTracking;
  final VoidCallback onSeen;
  final Widget child;

  @override
  State<SeenAfterPause> createState() => _SeenAfterPauseState();
}

class _SeenAfterPauseState extends State<SeenAfterPause> {
  static const _pause = Duration(milliseconds: 1500);

  ScrollPosition? _scroll;
  Timer? _timer;
  bool _isSeen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.removeListener(_check);
      _scroll = scroll?..addListener(_check);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  bool get _isVisible {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || box.size.height == 0) return false;
    final top = box.localToGlobal(Offset.zero).dy, screen = MediaQuery.sizeOf(context).height;
    final shown = (top + box.size.height).clamp(0, screen) - top.clamp(0, screen);
    return shown / box.size.height >= 0.6;
  }

  void _check() {
    if (!mounted || _isSeen) return;
    if (!widget.isTracking() || !_isVisible) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer(_pause, () {
      if (!mounted || !widget.isTracking() || !_isVisible) return _timer = null;
      _isSeen = true;
      widget.onSeen();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
