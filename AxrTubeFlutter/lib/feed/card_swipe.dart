import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../look/look.dart';
import '../transcript/transcript_screen.dart';
import 'video.dart';

/// Свайпы по карточке боевого режима. Вправо — открыть стенограмму,
/// влево — скачать звук заранее. Ролик при этом не запускается.
class CardSwipe extends StatefulWidget {
  const CardSwipe({required this.video, required this.child, super.key});

  final Video video;
  final Widget child;

  @override
  State<CardSwipe> createState() => _CardSwipeState();
}

class _CardSwipeState extends State<CardSwipe> with SingleTickerProviderStateMixin {
  /// Сколько нужно провести, чтобы действие сработало.
  static const _threshold = 84.0;

  late final AnimationController _back;
  double _distance = 0, _shift = 0, _from = 0;
  bool _isArmed = false;

  @override
  void initState() {
    super.initState();
    _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 280))
      ..addListener(() => setState(() => _shift = _from * (1 - Curves.easeOutCubic.transform(_back.value))));
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _follow(DragUpdateDetails drag) {
    _distance += drag.delta.dx;
    // Дальше порога карточка идёт туже: видно, что тянуть больше незачем.
    final size = _distance.abs(), extra = (size - _threshold).clamp(0, double.infinity);
    final isArmed = size >= _threshold;
    if (isArmed && !_isArmed) HapticFeedback.selectionClick();
    setState(() {
      _shift = (size.clamp(0, _threshold) + extra * 0.25) * _distance.sign;
      _isArmed = isArmed;
    });
  }

  void _finish({required bool isDone}) {
    if (isDone && _isArmed) _distance > 0 ? _openTranscript() : Scope.of(context).saves.download(widget.video);
    _distance = 0;
    _isArmed = false;
    _from = _shift;
    MediaQuery.disableAnimationsOf(context) ? setState(() => _shift = 0) : _back.forward(from: 0);
  }

  void _openTranscript() => Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => TranscriptScreen(video: widget.video)));

  @override
  Widget build(BuildContext context) => Semantics(
    customSemanticsActions: {
      const CustomSemanticsAction(label: 'Открыть стенограмму'): _openTranscript,
      const CustomSemanticsAction(label: 'Скачать звук'): () => Scope.of(context).saves.download(widget.video),
    },
    child: GestureDetector(
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: (_) => _back.stop(),
      onHorizontalDragUpdate: _follow,
      onHorizontalDragEnd: (_) => _finish(isDone: true),
      onHorizontalDragCancel: () => _finish(isDone: false),
      child: ClipRect(
        child: Stack(
          children: [
            if (_shift != 0) Positioned.fill(child: _hint(Look.of(context))),
            Transform.translate(
              offset: Offset(_shift, 0),
              child: ColoredBox(color: Look.of(context).background, child: widget.child),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _hint(Look look) {
    final isTranscript = _shift > 0, color = _isArmed ? look.chipSelectedText : look.accent;
    return ColoredBox(
      color: _isArmed ? look.accent : look.divider,
      child: Align(
        alignment: isTranscript ? Alignment.centerLeft : Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Icon(isTranscript ? Icons.format_quote : Icons.arrow_circle_down, size: 24, color: color),
              Text(
                isTranscript ? 'Стенограмма' : 'Скачать звук',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
