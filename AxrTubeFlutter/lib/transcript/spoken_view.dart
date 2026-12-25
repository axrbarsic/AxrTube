import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../journal/journal.dart';
import '../journal/journal_record.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../player/playback.dart';
import '../youtube/errors.dart';
import 'living_words.dart';
import 'spoken_list.dart';
import 'spoken_transcript.dart';
import 'transcript_style.dart';

/// Бегущая стенограмма под плеером боевого режима или на весь экран:
/// резиновое полотно, море слов, монолит или спокойный список.
class SpokenView extends StatefulWidget {
  const SpokenView({required this.onToggle, this.isStage = false, this.isCovered = false, super.key});

  /// Раскрывает полосу или закрывает сцену.
  final VoidCallback onToggle;
  final bool isStage;

  /// Полосу закрыла сцена: рисовать под ней незачем.
  final bool isCovered;

  @override
  State<SpokenView> createState() => _SpokenViewState();
}

class _SpokenViewState extends State<SpokenView> {
  late final Services _services = Scope.of(context);
  late final Playback _playback = _services.playback;
  String? _videoId, _problem;
  bool _canRetry = false;
  List<SpokenLine>? _lines;
  bool _isListening = false;

  /// YouTube назвал срок: спросим сами, когда он выйдет.
  Timer? _again;

  /// Видеочип отказался: дальше только спокойный список.
  bool _isRefused = false;
  bool? _wasLiving;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isListening) return;
    _isListening = true;
    _playback.addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    _again?.cancel();
    _playback.removeListener(_changed);
    super.dispose();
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
    _again?.cancel();
    if (mounted) setState(() {});
    try {
      final lines = SpokenTranscript.lines(await _services.transcripts.of(id));
      if (!mounted || id != _videoId) return;
      _lines = lines;
      if (lines.isEmpty) _problem = 'У этого ролика нет текста';
      _canRetry = false;
    } on Exception catch (error) {
      if (!mounted || id != _videoId) return;
      _canRetry = error is! Unavailable && error is! TooMany;
      if (error is TooMany) _again = Timer(error.wait, () => unawaited(_load()));
      _problem = switch (error) {
        TooMany() => error.message,
        Unavailable() => 'У этого ролика нет текста',
        _ => 'Текст не загрузился',
      };
    }
    setState(() {});
  }

  /// Живой вид не прочитать вслух, а при «Уменьшении движения» ему нечем быть.
  bool _isLiving(BuildContext context, TranscriptStyle style) {
    final isStill = MediaQuery.disableAnimationsOf(context), isRead = MediaQuery.accessibleNavigationOf(context);
    final isLiving = style != TranscriptStyle.calm && !_isRefused && !isStill && !isRead;
    if (_wasLiving != isLiving && !isLiving) {
      Journal.shared?.add(
        JournalLevel.notice,
        'effects',
        'спокойная стенограмма: движение $isStill, диктор $isRead, отказ $_isRefused',
      );
    }
    _wasLiving = isLiving;
    return isLiving;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _services.settings,
    builder: (context, _) {
      final look = Look.of(context), lines = _lines ?? const [], style = _services.settings.transcriptStyle;
      final isLiving = _isLiving(context, style) && lines.isNotEmpty;
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.isStage ? 0 : 12),
        child: ColoredBox(
          color: widget.isStage ? look.background : look.chip,
          child: Stack(
            children: [
              Positioned.fill(
                child: lines.isEmpty
                    ? Center(child: _note(look))
                    : isLiving
                    ? LivingWords(
                        key: ValueKey(style),
                        style: style,
                        lines: lines,
                        playback: _playback,
                        isStage: widget.isStage,
                        isCovered: widget.isCovered,
                        onToggle: widget.onToggle,
                        onFailed: () => setState(() => _isRefused = true),
                      )
                    : SpokenList(lines: lines, playback: _playback),
              ),
              Positioned(top: 4, right: 4, child: _buttons(look, isLiving ? style : null)),
            ],
          ),
        ),
      );
    },
  );

  Widget _buttons(Look look, TranscriptStyle? style) => Row(
    children: [
      if (style != null)
        // Значок вида, который откроется следующим.
        _button(
          look,
          switch (style.next) {
            TranscriptStyle.sea => Icons.auto_awesome,
            TranscriptStyle.wall => Icons.format_align_justify,
            _ => Icons.waves,
          },
          'Вид стенограммы: ${style.title}',
          () => _services.settings.transcriptStyle = style.next,
        ),
      _button(
        look,
        widget.isStage ? Icons.close_fullscreen : Icons.open_in_full,
        widget.isStage ? 'Свернуть стенограмму' : 'Стенограмма на весь экран',
        widget.onToggle,
      ),
    ],
  );

  Widget _button(Look look, IconData icon, String label, VoidCallback onTap) {
    final side = widget.isStage ? 38.0 : 28.0;
    return Press(
      label: label,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Container(
          width: side,
          height: side,
          decoration: BoxDecoration(color: look.background.withValues(alpha: 0.55), shape: BoxShape.circle),
          child: Icon(icon, size: widget.isStage ? 18 : 15, color: look.accent),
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
