import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../feed/wording.dart';
import '../look/glow.dart';
import '../look/look.dart';
import 'playback.dart';
import 'touch.dart';

/// Полоса перемотки: просмотренное, скачанное, вставки спонсоров и главы.
/// Палец ловит вся зона высотой 44 точки, сама полоса внутри неё тоньше.
class SeekBar extends StatefulWidget {
  const SeekBar({
    required this.playback,
    this.hands,
    this.isInline = false,
    this.track = const Color(0x66FFFFFF),
    super.key,
  });

  /// Зона касания над краем видео и под ним.
  static const above = 34.0, below = 10.0, height = above + below;

  final Playback playback;

  /// Кнопки плеера, рядом с которыми лежит полоса.
  final StageHands? hands;

  /// Между другими кнопками, по центру зоны касания; иначе на нижнем краю видео.
  final bool isInline;
  final Color track;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  late final StageHands _hands = widget.hands ?? StageHands();
  ScrubGrip? _grip;

  /// Место, куда уже перемотали, пока плеер о нём не сообщил.
  Duration? _wanted;

  Duration get _length => widget.playback.length;

  double _x(double width) {
    final all = _length.inMilliseconds, place = _hands.scrub ?? _wanted ?? widget.playback.state.value.position;
    return all <= 0 ? 0 : width * (place.inMilliseconds / all).clamp(0, 1);
  }

  void _follow(double finger, double width) {
    final part = _grip?.fraction(finger, width);
    if (part != null) _hands.setScrub(_length * part);
  }

  void _begin(double finger, double width) {
    if (_length <= Duration.zero) return;
    _grip = ScrubGrip(finger: finger, knob: _x(width));
    HapticFeedback.selectionClick();
    _follow(finger, width);
  }

  Future<void> _commit() async {
    final place = _hands.scrub;
    _grip = null;
    if (place == null) return;
    HapticFeedback.lightImpact();
    _wanted = place;
    _hands.setScrub(null);
    await widget.playback.player.seek(place);
    if (mounted) setState(() => _wanted = null);
  }

  void _cancel() {
    _grip = null;
    _hands.setScrub(null);
  }

  Duration _beside(int seconds) {
    final to = widget.playback.state.value.position + Duration(seconds: seconds);
    return to < Duration.zero ? Duration.zero : (to > _length ? _length : to);
  }

  void _nudge(int seconds) => widget.playback.skip(Duration(seconds: seconds));

  @override
  void dispose() {
    if (widget.hands == null) _hands.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_hands, widget.playback, widget.playback.state, widget.playback.sponsors]),
    builder: (context, _) => Semantics(
      slider: true,
      label: 'Перемотка',
      value: '${Wording.clock(_hands.scrub ?? widget.playback.state.value.position)} из ${Wording.clock(_length)}',
      increasedValue: Wording.clock(_beside(TapSeek.step)),
      decreasedValue: Wording.clock(_beside(-TapSeek.step)),
      onIncrease: () => _nudge(TapSeek.step),
      onDecrease: () => _nudge(-TapSeek.step),
      child: SizedBox(
        height: SeekBar.height,
        child: LayoutBuilder(
          builder: (context, size) {
            final width = size.maxWidth;
            // Палец на полосе сразу принадлежит ей: ни список, ни плеер его не перехватят.
            return RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                  EagerGestureRecognizer.new,
                  (_) {},
                ),
              },
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (touch) => _begin(touch.localPosition.dx, width),
                onPointerMove: (touch) => _follow(touch.localPosition.dx, width),
                onPointerUp: (_) => _commit(),
                onPointerCancel: (_) => _cancel(),
                child: _bar(width),
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _bar(double width) {
    final isHeld = _hands.scrub != null, isWide = widget.isInline || _hands.areControlsVisible;
    final double thickness = isHeld ? 16 : (isWide ? 10 : 8), knob = isHeld ? 30 : (isWide ? 20 : 0);
    final bottom = widget.isInline ? (SeekBar.height + thickness) / 2 : SeekBar.above, x = _x(width);
    final isBright = widget.playback.settings.brightEffects;
    const time = Duration(milliseconds: 180);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        AnimatedPositioned(
          duration: time,
          left: 0,
          right: 0,
          top: bottom - thickness,
          height: thickness,
          child: GlowFlash(
            tint: Glow.blue,
            isOn: isBright,
            radius: 2,
            trigger: widget.playback.isFullyLoaded,
            child: CustomPaint(
              size: Size.infinite,
              painter: _BarPainter(playback: widget.playback, x: x, track: widget.track),
            ),
          ),
        ),
        AnimatedPositioned(
          duration: _grip == null ? time : Duration.zero,
          left: x - knob / 2,
          top: bottom - thickness / 2 - knob / 2,
          width: knob,
          height: knob,
          child: CustomPaint(
            painter: _KnobPainter(glow: isHeld && isBright ? Glow.tint(Look.of(context), Glow.red) : null),
          ),
        ),
        if (_hands.scrub case final place?)
          // Время под пальцем, но выше него: сам палец закрывает полосу.
          Positioned(
            left: (x - 46).clamp(6, width - 98 < 6 ? 6 : width - 98).toDouble(),
            top: bottom - thickness - 62,
            child: Container(
              width: 92,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: const Color(0xD9000000), borderRadius: BorderRadius.circular(19)),
              child: Text(
                Wording.clock(place),
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Бегунок; под пальцем он светится.
class _KnobPainter extends CustomPainter {
  const _KnobPainter({this.glow});

  final Color? glow;

  @override
  void paint(Canvas canvas, Size size) {
    final place = Offset.zero & size;
    canvas.drawOval(place, Paint()..color = Look.played);
    if (glow case final tint?) paintGlow(canvas, place, tint, radius: size.width / 2, heat: 0.9);
  }

  @override
  bool shouldRepaint(_KnobPainter old) => old.glow != glow;
}

class _BarPainter extends CustomPainter {
  _BarPainter({required this.playback, required this.x, required this.track});

  final Playback playback;
  final double x;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final all = playback.length.inMilliseconds;
    double at(Duration time) => all <= 0 ? 0 : size.width * (time.inMilliseconds / all).clamp(0, 1);
    void fill(double from, double to, Color color) =>
        canvas.drawRect(Rect.fromLTRB(from, 0, to, size.height), Paint()..color = color);
    fill(0, size.width, track);
    fill(0, playback.isFullyLoaded ? size.width : at(playback.state.value.buffered), Look.cached);
    if (!playback.isFullyLoaded) {
      for (final part in playback.state.value.kept) {
        fill(at(part.from), at(part.to), Look.cached);
      }
    }
    for (final part in playback.sponsors.parts) {
      final from = at(part.start), to = at(part.end);
      fill(from, to - from < 2 ? from + 2 : to, Color(part.kind.color));
    }
    fill(0, x, Look.played);
    for (final chapter in (playback.page?.chapters ?? const []).skip(1)) {
      fill(at(chapter.start) - 1, at(chapter.start) + 1, Colors.black);
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => true;
}
