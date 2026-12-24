import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../app/look.dart';
import '../app/services.dart';
import '../player/playback.dart';
import 'web_vtt.dart';

/// Стенограмма. Если этот ролик играет, текст бежит за голосом; нажатие на строку перематывает.
class TranscriptView extends StatefulWidget {
  const TranscriptView({required this.videoId, super.key});

  final String videoId;

  @override
  State<TranscriptView> createState() => _TranscriptViewState();
}

class _TranscriptViewState extends State<TranscriptView> {
  /// После прокрутки рукой какое-то время не уводим текст обратно.
  static const _handsOff = Duration(seconds: 5);

  final _center = GlobalKey(), _line = GlobalKey();
  final _scroll = ScrollController();
  late final Playback _playback = Scope.of(context).playback;
  List<Cue>? _cues;
  String? _problem;

  /// Строка, от которой список растёт в обе стороны: к ней можно прыгнуть, не считая высоту остальных.
  int _anchor = 0;
  int _current = -1;
  DateTime _touched = DateTime(0);
  bool _isListening = false;

  bool get _isPlaying => _playback.current?.id == widget.videoId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isListening) return;
    _isListening = true;
    _playback.state.addListener(_follow);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(TranscriptView old) {
    super.didUpdateWidget(old);
    if (old.videoId != widget.videoId) unawaited(_load());
  }

  Future<void> _load() async {
    final id = widget.videoId;
    setState(() {
      _cues = null;
      _problem = null;
      _current = -1;
      _anchor = 0;
    });
    List<Cue>? cues;
    String? problem;
    try {
      cues = await Scope.of(context).transcripts.of(id);
    } on Exception catch (error) {
      problem = '$error';
    }
    if (!mounted || id != widget.videoId) return;
    setState(() {
      _cues = cues;
      _problem = problem;
    });
    _follow();
  }

  /// Последняя реплика, которая уже началась.
  static int cueAt(List<Cue> cues, Duration position) {
    var low = 0, high = cues.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      cues[middle].start <= position ? low = middle + 1 : high = middle;
    }
    return low - 1;
  }

  void _follow() {
    final cues = _cues;
    if (cues == null || !_isPlaying) return;
    final now = cueAt(cues, _playback.state.value.position);
    if (now == _current || now < 0) return;
    final isFree = DateTime.now().difference(_touched) > _handsOff, isFar = (now - _current).abs() > 8;
    setState(() {
      _current = now;
      if (isFree && isFar) _anchor = now;
    });
    if (!isFree) return;
    if (isFar && _scroll.hasClients) _scroll.jumpTo(0);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final line = _line.currentContext;
      if (line == null || !line.mounted || isFar) return;
      unawaited(
        Scrollable.ensureVisible(
          line,
          alignment: 0.4,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  @override
  void dispose() {
    _playback.state.removeListener(_follow);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cues = _cues;
    if (_problem case final problem?) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(problem, textAlign: TextAlign.center),
            TextButton(onPressed: _load, child: const Text('Повторить')),
          ],
        ),
      );
    }
    if (cues == null) return const Center(child: CircularProgressIndicator());
    Widget line(int index) => _Line(
      key: index == _current ? _line : null,
      cue: cues[index],
      isCurrent: index == _current,
      isPast: index < _current,
      playback: _playback,
      onTap: _isPlaying ? () => _playback.player.seek(cues[index].start) : null,
    );
    return NotificationListener<ScrollStartNotification>(
      onNotification: (start) {
        if (start.dragDetails != null) _touched = DateTime.now();
        return false;
      },
      child: CustomScrollView(
        controller: _scroll,
        center: _center,
        anchor: 0.35,
        slivers: [
          SliverList.builder(itemCount: _anchor, itemBuilder: (_, index) => line(_anchor - 1 - index)),
          SliverList.builder(
            key: _center,
            itemCount: cues.length - _anchor,
            itemBuilder: (_, index) => line(_anchor + index),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 240)),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.cue,
    required this.isCurrent,
    required this.isPast,
    required this.playback,
    this.onTap,
    super.key,
  });

  final Cue cue;
  final bool isCurrent, isPast;
  final Playback playback;
  final VoidCallback? onTap;

  static const _style = TextStyle(fontSize: 22, height: 1.35, fontWeight: FontWeight.w600);
  static const _waiting = Color(0x99FFFFFF), _past = Color(0x66FFFFFF);

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: isCurrent
          ? _SpokenText(cue: cue, playback: playback, style: _style)
          : Text(cue.text, style: _style.copyWith(color: isPast ? _past : _waiting)),
    ),
  );
}

/// Слова загораются вместе с голосом. Плеер сообщает место дважды в секунду,
/// между сообщениями время считаем сами.
class _SpokenText extends StatefulWidget {
  const _SpokenText({required this.cue, required this.playback, required this.style});

  final Cue cue;
  final Playback playback;
  final TextStyle style;

  @override
  State<_SpokenText> createState() => _SpokenTextState();
}

class _SpokenTextState extends State<_SpokenText> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _sinceReport = Stopwatch()..start();
  int _spoken = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => _count());
    widget.playback.state.addListener(_heard);
    _heard();
  }

  void _heard() {
    _sinceReport.reset();
    final isNeeded = widget.playback.state.value.isPlaying && widget.cue.wordStarts != null;
    if (isNeeded && !_ticker.isActive) unawaited(_ticker.start());
    if (!isNeeded && _ticker.isActive) _ticker.stop();
    _count();
  }

  void _count() {
    final starts = widget.cue.wordStarts;
    if (starts == null) return;
    final state = widget.playback.state.value;
    final passed = state.isPlaying ? _sinceReport.elapsed * widget.playback.speed : Duration.zero;
    final spoken = starts.where((start) => start <= state.position + passed).length;
    if (spoken != _spoken) setState(() => _spoken = spoken);
  }

  @override
  void dispose() {
    widget.playback.state.removeListener(_heard);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.cue.wordStarts == null) return Text(widget.cue.text, style: widget.style.copyWith(color: Look.mint));
    final words = widget.cue.text.split(' ');
    return Text.rich(
      TextSpan(
        style: widget.style,
        children: [
          TextSpan(
            text: words.take(_spoken).join(' '),
            style: const TextStyle(color: Look.mint),
          ),
          if (_spoken < words.length)
            TextSpan(
              text: '${_spoken > 0 ? ' ' : ''}${words.skip(_spoken).join(' ')}',
              style: const TextStyle(color: Colors.white),
            ),
        ],
      ),
    );
  }
}
