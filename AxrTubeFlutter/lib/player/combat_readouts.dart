import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../feed/wording.dart';
import '../look/look.dart';
import 'playback.dart';
import 'traffic.dart';

/// Две цифры и одна фраза: как быстро качается, сколько потрачено и на сколько хватит без сети.
class CombatReadouts extends StatefulWidget {
  const CombatReadouts({required this.playback, super.key});

  final Playback playback;

  @override
  State<CombatReadouts> createState() => _CombatReadoutsState();
}

class _CombatReadoutsState extends State<CombatReadouts> {
  Timer? _clock;

  Playback get _playback => widget.playback;

  @override
  void initState() {
    super.initState();
    _playback.state.addListener(_wake);
    _wake();
  }

  /// Цифры меняются, пока что-то качается; в тишине часы стоят.
  void _wake() {
    if (_clock != null || _playback.traffic.isQuiet(DateTime.now())) return;
    _clock = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_playback.traffic.isQuiet(DateTime.now())) {
        _clock?.cancel();
        _clock = null;
      }
      if (TickerMode.valuesOf(context).enabled) setState(() {});
    });
  }

  @override
  void dispose() {
    _playback.state.removeListener(_wake);
    _clock?.cancel();
    super.dispose();
  }

  String get _supply {
    if (_playback.isFullyLoaded) return 'Ролик скачан целиком, сеть не нужна';
    if (_playback.isRepairing) return 'Ждём сеть…';
    if (_playback.isOpening) return 'Подключаюсь…';
    final ahead = _playback.supply;
    return ahead.inSeconds < 1 ? 'Запаса пока нет' : 'Без сети доиграет ещё ${Wording.clock(ahead)}';
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), speed = _playback.traffic.speed(DateTime.now());
    return IgnorePointer(
      child: Column(
        spacing: 8,
        children: [
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: _Card(
                  'Скорость',
                  '${Traffic.bytes(speed)}/с',
                  child: SpeedCurve(traffic: _playback.traffic, isMoving: _clock != null),
                ),
              ),
              Expanded(
                child: _Card(
                  'Потрачено на ролик',
                  Traffic.kilobytes(_playback.traffic.total),
                  child: Row(
                    spacing: 6,
                    children: [
                      CircleAvatar(radius: 4.5, backgroundColor: speed > 0 ? look.accent : look.divider),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            speed > 0 ? 'Качается' : 'Сейчас не качает',
                            maxLines: 1,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: look.secondary),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _supply,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: look.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Крупное число с мелкой единицей и строка под ним.
class _Card extends StatelessWidget {
  const _Card(this.title, this.value, {required this.child});

  final String title, value;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), cut = value.lastIndexOf(' ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          // Крупный системный шрифт сжимает подпись, а не обрезает её.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              title,
              maxLines: 1,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: look.secondary),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                text: value.substring(0, cut),
                style: const TextStyle(fontSize: 36, height: 1.15, fontWeight: FontWeight.bold),
                children: [
                  TextSpan(
                    text: value.substring(cut),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              maxLines: 1,
              style: TextStyle(color: look.accent, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          SizedBox(height: 22, child: child),
        ],
      ),
    );
  }
}

/// Скорость за последние полминуты. Едет на полной частоте экрана, а в тишине стоит.
class SpeedCurve extends StatefulWidget {
  const SpeedCurve({required this.traffic, required this.isMoving, super.key});

  final Traffic traffic;
  final bool isMoving;

  @override
  State<SpeedCurve> createState() => _SpeedCurveState();
}

class _SpeedCurveState extends State<SpeedCurve> with SingleTickerProviderStateMixin {
  final _frame = ValueNotifier(0);
  late final Ticker _ticker = createTicker((_) => _frame.value++);

  void _tick() {
    if (widget.isMoving == _ticker.isActive) return;
    widget.isMoving ? unawaited(_ticker.start()) : _ticker.stop();
  }

  @override
  void initState() {
    super.initState();
    _tick();
  }

  @override
  void didUpdateWidget(SpeedCurve old) {
    super.didUpdateWidget(old);
    _tick();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(size: Size.infinite, painter: _CurvePainter(widget.traffic, Look.of(context).accent, _frame)),
  );
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.traffic, this.ink, Listenable frame) : super(repaint: frame);

  final Traffic traffic;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final values = traffic.curve(DateTime.now());
    final top = Traffic.scaleTop(values.fold(0, (peak, value) => value > peak ? value : peak));
    final line = Path();
    for (final (place, value) in values.indexed) {
      final x = size.width * place / (values.length - 1), y = 1 + (size.height - 2) * (1 - value / top);
      place == 0 ? line.moveTo(x, y) : line.lineTo(x, y);
    }
    final area = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas
      ..drawPath(area, Paint()..color = ink.withValues(alpha: 0.22))
      ..drawPath(
        line,
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_CurvePainter old) => true;
}
