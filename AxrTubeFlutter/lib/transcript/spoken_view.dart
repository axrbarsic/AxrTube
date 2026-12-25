import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../player/playback.dart';
import '../youtube/errors.dart';
import 'spoken_line.dart';
import 'spoken_transcript.dart';

/// Бегущая стенограмма под плеером боевого режима или на весь экран. Касание фразы перематывает к ней.
/// Список можно листать, слежение на это время замирает.
class SpokenView extends StatefulWidget {
  const SpokenView({required this.onToggle, this.isStage = false, super.key});

  /// Раскрывает полосу или закрывает сцену.
  final VoidCallback onToggle;
  final bool isStage;

  @override
  State<SpokenView> createState() => _SpokenViewState();
}

class _SpokenViewState extends State<SpokenView> with SingleTickerProviderStateMixin {
  static const _handsOff = Duration(seconds: 4);

  final _center = GlobalKey(), _now = GlobalKey();
  final _scroll = ScrollController();
  late final Services _services = Scope.of(context);
  late final Playback _playback = _services.playback;
  late final Ticker _ticker = createTicker((_) => _listen());

  /// Плеер сообщает место четыре раза в секунду, между сообщениями время считаем сами.
  final _sinceReport = Stopwatch()..start();
  String? _videoId, _problem;
  bool _canRetry = false;
  List<SpokenLine>? _lines;

  /// Фраза, от которой список растёт в обе стороны: к ней можно прыгнуть, не считая высоту остальных.
  int _anchor = 0, _line = -1, _word = -1;
  Timer? _release;
  bool _isListening = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isListening) return;
    _isListening = true;
    _playback.state.addListener(_heard);
    _playback.addListener(_changed);
    _changed();
  }

  void _changed() {
    final id = _playback.current?.id;
    if (id == null || id == _videoId) return;
    _videoId = id;
    unawaited(_load());
  }

  Future<void> _load() async {
    final id = _videoId!;
    _lines = null;
    _problem = null;
    _line = _word = -1;
    _anchor = 0;
    if (mounted) setState(() {});
    try {
      final lines = SpokenTranscript.lines(await _services.transcripts.of(id));
      if (!mounted || id != _videoId) return;
      _lines = lines;
      if (lines.isEmpty) _problem = 'У этого ролика нет текста';
      _canRetry = false;
    } on Exception catch (error) {
      if (!mounted || id != _videoId) return;
      _canRetry = error is! Unavailable;
      _problem = _canRetry ? 'Текст не загрузился' : 'У этого ролика нет текста';
    }
    setState(() {});
    _heard();
  }

  void _heard() {
    _sinceReport.reset();
    final isNeeded = _playback.state.value.isPlaying && (_lines?.isNotEmpty ?? false);
    if (isNeeded && !_ticker.isActive) unawaited(_ticker.start());
    if (!isNeeded && _ticker.isActive) _ticker.stop();
    _listen();
  }

  void _listen() {
    final lines = _lines;
    if (lines == null || lines.isEmpty) return;
    final state = _playback.state.value;
    final time = state.position + (state.isPlaying ? _sinceReport.elapsed * _playback.speed : Duration.zero);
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
    HapticFeedback.lightImpact();
    _release?.cancel();
    _release = null;
    unawaited(_playback.player.seek(line.start));
  }

  @override
  void dispose() {
    _playback.state.removeListener(_heard);
    _playback.removeListener(_changed);
    _release?.cancel();
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), lines = _lines;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.isStage ? 0 : 12),
      child: ColoredBox(
        color: widget.isStage ? look.background : look.chip,
        child: Stack(
          children: [
            Positioned.fill(child: lines == null || lines.isEmpty ? Center(child: _note(look)) : _text(lines)),
            Positioned(top: 4, right: 4, child: _toggle(look)),
          ],
        ),
      ),
    );
  }

  Widget _toggle(Look look) {
    final side = widget.isStage ? 38.0 : 28.0;
    return Press(
      label: widget.isStage ? 'Свернуть стенограмму' : 'Стенограмма на весь экран',
      onTap: widget.onToggle,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Container(
          width: side,
          height: side,
          decoration: BoxDecoration(color: look.background.withValues(alpha: 0.55), shape: BoxShape.circle),
          child: Icon(
            widget.isStage ? Icons.close_fullscreen : Icons.open_in_full,
            size: widget.isStage ? 18 : 15,
            color: look.accent,
          ),
        ),
      ),
    );
  }

  Widget _text(List<SpokenLine> lines) {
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

  Widget _note(Look look) => Padding(
    padding: const EdgeInsets.all(16),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        if (_problem == null) SizedBox.square(dimension: 20, child: CircularProgressIndicator(color: look.accent)),
        Flexible(
          child: Text(_problem ?? 'Загружаю текст', style: TextStyle(fontSize: 15, color: look.secondary)),
        ),
        if (_problem != null && _canRetry)
          Press(
            squeezes: false,
            onTap: _load,
            child: Text(
              'Повторить',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: look.accent),
            ),
          ),
      ],
    ),
  );
}
