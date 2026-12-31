import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../look/touch.dart';
import '../player/playback.dart';
import 'spoken_line.dart';
import 'spoken_transcript.dart';

/// Спокойная стенограмма: список фраз идёт за голосом, касание перематывает к фразе.
/// Список можно листать, слежение на это время замирает.
class SpokenList extends StatefulWidget {
  const SpokenList({required this.lines, required this.playback, this.origin, super.key});

  final List<SpokenLine> lines;
  final Playback playback;

  /// Где в ролике то, что сказано в этом месте стенограммы.
  final Duration Function(Duration place)? origin;

  @override
  State<SpokenList> createState() => _SpokenListState();
}

class _SpokenListState extends State<SpokenList> with SingleTickerProviderStateMixin {
  static const _handsOff = Duration(seconds: 4);

  final _center = GlobalKey(), _now = GlobalKey();
  final _scroll = ScrollController();
  late final Ticker _ticker = createTicker((_) => _listen());

  /// Плеер сообщает место четыре раза в секунду, между сообщениями время считаем сами.
  final _sinceReport = Stopwatch()..start();

  /// Фраза, от которой список растёт в обе стороны: к ней можно прыгнуть, не считая высоту остальных.
  int _anchor = 0, _line = -1, _word = -1;
  Timer? _release;

  @override
  void initState() {
    super.initState();
    widget.playback.state.addListener(_heard);
    _heard();
  }

  @override
  void didUpdateWidget(SpokenList old) {
    super.didUpdateWidget(old);
    if (identical(old.lines, widget.lines)) return;
    _line = _word = -1;
    _anchor = 0;
    _heard();
  }

  void _heard() {
    _sinceReport.reset();
    final isNeeded = widget.playback.state.value.isPlaying;
    if (isNeeded && !_ticker.isActive) unawaited(_ticker.start());
    if (!isNeeded && _ticker.isActive) _ticker.stop();
    _listen();
  }

  void _listen() {
    final lines = widget.lines, state = widget.playback.state.value;
    final time = state.position + (state.isPlaying ? _sinceReport.elapsed * widget.playback.speed : Duration.zero);
    final line = SpokenTranscript.lineAt(lines, time), word = line < 0 ? -1 : lines[line].wordAt(time);
    if (line == _line && word == _word) return;
    final isNew = line != _line, isFar = (line - _line).abs() > 8, isFree = _release == null;
    setState(() {
      _line = line;
      _word = word;
      if (isNew && isFar && isFree && line >= 0) _anchor = line;
    });
    if (isNew && isFree) _show(isFar: isFar);
  }

  void _show({required bool isFar}) {
    if (isFar && _scroll.hasClients) return _scroll.jumpTo(0);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final line = _now.currentContext;
      if (line == null || !line.mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          line,
          alignment: 0.35,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  void _hold() {
    _release?.cancel();
    _release = Timer(_handsOff, () {
      _release = null;
      if (_line >= 0 && _now.currentContext == null) {
        setState(() => _anchor = _line);
        return _show(isFar: true);
      }
      _show(isFar: false);
    });
  }

  void _jump(SpokenLine line) {
    Touch.act();
    _release?.cancel();
    _release = null;
    unawaited(widget.playback.player.seek(widget.origin?.call(line.start) ?? line.start));
  }

  @override
  void dispose() {
    widget.playback.state.removeListener(_heard);
    _release?.cancel();
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lines;
    Widget line(int index) => Padding(
      key: index == _line ? _now : null,
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _jump(lines[index]),
        child: SpokenLineText(line: lines[index], isPast: index < _line, word: index == _line ? _word : null),
      ),
    );
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (scroll) {
        if (scroll.dragDetails != null) _hold();
        return true;
      },
      // Строки мягко исчезают у краёв окна.
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (area) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
          stops: [0, 0.1, 0.85, 1],
        ).createShader(area),
        child: CustomScrollView(
          controller: _scroll,
          center: _center,
          anchor: 0.12,
          slivers: [
            SliverList.builder(itemCount: _anchor, itemBuilder: (_, index) => line(_anchor - 1 - index)),
            SliverList.builder(
              key: _center,
              itemCount: lines.length - _anchor,
              itemBuilder: (_, index) => line(_anchor + index),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 120)),
          ],
        ),
      ),
    );
  }
}
