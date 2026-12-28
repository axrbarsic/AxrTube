import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../look/look.dart';
import 'film_pulse.dart';

/// Клетка карты: сколько в ней уже есть, качается ли и когда пришла.
typedef PieceCell = ({double part, bool isLoading, DateTime? arrived});

/// Раскладка карты. Мелких кусков бывают тысячи: тогда соседние складываются в одну клетку.
class PieceGrid {
  PieceGrid(this.count, double width) : columns = max(1, ((width + _gap) / _step).floor()) {
    side = (width + _gap) / columns - _gap;
  }

  static const most = 160, _step = 16.0, _gap = 3.0;

  static int cellsFor(int pieces) => min(pieces, most);

  final int count, columns;
  late final double side;

  double get height => count == 0 ? 0 : (count / columns).ceil() * (side + _gap) - _gap;

  Rect at(int index) => Rect.fromLTWH(index % columns * (side + _gap), index ~/ columns * (side + _gap), side, side);

  /// Клетка под пальцем; за краями — ближайшая.
  int under(Offset place) {
    final column = (place.dx / (side + _gap)).floor().clamp(0, columns - 1);
    final row = (place.dy / (side + _gap)).floor().clamp(0, (count - 1) ~/ columns);
    return min(count - 1, row * columns + column);
  }

  static List<PieceCell> cells(FilmPulse pulse, Map<int, DateTime> arrived) {
    final pieces = pulse.have.length, count = cellsFor(pieces);
    return [
      for (var cell = 0; cell < count; cell++)
        () {
          final from = cell * pieces ~/ count, to = max(from + 1, (cell + 1) * pieces ~/ count);
          var part = 0.0, isLoading = false;
          DateTime? fresh;
          for (var piece = from; piece < to; piece++) {
            final loading = pulse.loading[piece];
            part += pulse.have[piece] ? 1 : loading ?? 0;
            isLoading |= loading != null && !pulse.have[piece];
            if (arrived[piece] case final at? when fresh == null || at.isAfter(fresh)) fresh = at;
          }
          return (part: part / (to - from), isLoading: isLoading, arrived: fresh);
        }(),
    ];
  }
}

/// Карта кусков фильма: что уже здесь, что в пути и где сейчас плеер. Нажать или провести пальцем — перемотать.
class PieceMap extends StatefulWidget {
  const PieceMap({required this.pulse, required this.arrived, required this.onAim, required this.onLeap, super.key});

  final FilmPulse pulse;
  final Map<int, DateTime> arrived;

  /// Палец выбирает место: доля фильма, `null` — отпустил.
  final ValueChanged<double?> onAim;
  final ValueChanged<double> onLeap;

  @override
  State<PieceMap> createState() => _PieceMapState();
}

class _PieceMapState extends State<PieceMap> with SingleTickerProviderStateMixin {
  final _frame = ValueNotifier(Duration.zero);
  late final Ticker _ticker = createTicker((time) => _frame.value = time);
  int? _aim;
  bool _isDragged = false;

  /// Когда ничего не качается, карта стоит и батарею не ест.
  void _tick() {
    final isMoving = widget.pulse.loading.isNotEmpty || widget.arrived.isNotEmpty;
    if (isMoving == _ticker.isActive) return;
    isMoving ? unawaited(_ticker.start()) : _ticker.stop();
  }

  @override
  void initState() {
    super.initState();
    _tick();
  }

  @override
  void didUpdateWidget(PieceMap old) {
    super.didUpdateWidget(old);
    _tick();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _point(PieceGrid grid, Offset place) {
    final cell = grid.under(place);
    if (cell == _aim) return;
    setState(() => _aim = cell);
    widget.onAim(cell / grid.count);
  }

  void _drop({int? leapOf}) {
    final aim = _aim;
    setState(() => _aim = null);
    _isDragged = false;
    widget.onAim(null);
    if (aim != null && leapOf != null) widget.onLeap(aim / leapOf);
  }

  @override
  Widget build(BuildContext context) {
    final cells = PieceGrid.cells(widget.pulse, widget.arrived), pieces = widget.pulse.have.length;
    return LayoutBuilder(
      builder: (context, box) {
        final grid = PieceGrid(cells.length, box.maxWidth), reading = widget.pulse.reading;
        return Semantics(
          label: 'Карта фильма. Нажмите, чтобы перемотать',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (touch) => _point(grid, touch.localPosition),
            onTapUp: (_) => _drop(leapOf: grid.count),
            onTapCancel: () => _isDragged || _aim == null ? null : _drop(),
            onHorizontalDragStart: (touch) {
              _isDragged = true;
              _point(grid, touch.localPosition);
            },
            onHorizontalDragUpdate: (touch) => _point(grid, touch.localPosition),
            onHorizontalDragEnd: (_) => _drop(leapOf: grid.count),
            // Палец подняли, не поведя: это нажатие, клетку заберёт onTapUp.
            onHorizontalDragCancel: () => _isDragged ? _drop() : null,
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size(box.maxWidth, grid.height),
                painter: _MapPainter(
                  grid,
                  cells,
                  Look.of(context),
                  _frame,
                  reading: reading == null || pieces == 0 ? null : reading * cells.length ~/ pieces,
                  aim: _aim,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter(this.grid, this.cells, this.look, this.frame, {required this.reading, required this.aim})
    : super(repaint: frame);

  /// Столько секунд свежий кусок остывает от светлого к синему.
  static const _cooling = 0.9, _fresh = Color(0xFFBFE4FF);

  final PieceGrid grid;
  final List<PieceCell> cells;
  final Look look;
  final ValueNotifier<Duration> frame;
  final int? reading, aim;

  @override
  void paint(Canvas canvas, Size size) {
    final now = DateTime.now(), ink = Paint(), round = Radius.circular(grid.side * 0.22);
    final wave = frame.value.inMicroseconds / 1e6 * 2 * pi / 1.2;
    for (final (index, cell) in cells.indexed) {
      final place = grid.at(index), shape = RRect.fromRectAndRadius(place, round);
      canvas.drawRRect(shape, ink..color = look.track);
      if (cell.isLoading) {
        final breath = 0.5 + 0.5 * sin(wave - index * 0.5);
        canvas
          ..drawRRect(shape, ink..color = Look.cached.withValues(alpha: 0.12 + 0.22 * breath))
          ..save()
          ..clipRect(Rect.fromLTRB(place.left, place.bottom - place.height * cell.part, place.right, place.bottom))
          ..drawRRect(shape, ink..color = Look.cached.withValues(alpha: 0.75 + 0.25 * breath))
          ..restore();
      } else if (cell.part > 0) {
        final age = cell.arrived == null ? _cooling : now.difference(cell.arrived!).inMilliseconds / 1000;
        final heat = (1 - age / _cooling).clamp(0.0, 1.0);
        final color = Color.lerp(Look.cached.withValues(alpha: 0.3 + 0.7 * cell.part), _fresh, heat)!;
        canvas.drawRRect(shape.inflate(heat * 1.5), ink..color = color);
      }
    }
    if (reading case final at? when at < cells.length) _ring(canvas, at, Look.played);
    if (aim case final at?) _ring(canvas, at, look.primary);
  }

  void _ring(Canvas canvas, int index, Color color) => canvas.drawRRect(
    RRect.fromRectAndRadius(grid.at(index).inflate(1), Radius.circular(grid.side * 0.3)),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5,
  );

  @override
  bool shouldRepaint(_MapPainter old) => true;
}
