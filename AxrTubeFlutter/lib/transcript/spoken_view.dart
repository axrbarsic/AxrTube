import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../dub/start_dub.dart';
import '../effects/effect_channel.dart';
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
  const SpokenView({
    required this.onToggle,
    this.isStage = false,
    this.isCovered = false,
    this.isBare = false,
    super.key,
  });

  /// Раскрывает полосу или закрывает сцену.
  final VoidCallback onToggle;
  final bool isStage;

  /// Без кнопок: на телевизоре нажимать нечем.
  final bool isBare;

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

  /// Слова русского голоса и его время: пока он говорит, стенограмма идёт за ним.
  List<SpokenLine>? _voiced;
  bool _isListening = false, _isAsked = false;
  late final StreamSubscription<String> _renewed;
  late final AppLifecycleListener _phases;

  /// YouTube назвал срок: спросим сами, когда он выйдет.
  Timer? _again;

  /// Видеочип отказался: дальше только спокойный список.
  bool _isRefused = false;
  bool? _wasLiving;
  final _frames = ValueNotifier('');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isListening) return;
    _isListening = true;
    _playback.addListener(_changed);
    _services.settings.addListener(_changed);
    _services.voiceWords?.addListener(_voice);
    _voice();
    // Телефон перевёл текст: берём его уже готовым.
    _renewed = _services.transcripts.renewed.listen((id) => id == _videoId ? unawaited(_load()) : null);
    _phases = AppLifecycleListener(onResume: _changed);
    _changed();
  }

  @override
  void dispose() {
    _again?.cancel();
    _playback.removeListener(_changed);
    _services.settings.removeListener(_changed);
    _services.voiceWords?.removeListener(_voice);
    unawaited(_renewed.cancel());
    _phases.dispose();
    _frames.dispose();
    super.dispose();
  }

  void _voice() {
    final words = _services.voiceWords?.value;
    final isHere = words != null && words.id == _playback.current?.id;
    if (!isHere && _voiced == null) return;
    _voiced = isHere ? SpokenTranscript.lines(words.cues) : null;
    if (mounted) setState(() {});
  }

  void _changed() {
    final id = _playback.current?.id;
    if (id == null || !mounted) return;
    if (id != _videoId) {
      _again?.cancel();
      _videoId = id;
      _isAsked = false;
      _lines = null;
      _problem = null;
      setState(() {});
    }
    // Пока внизу бежит код, текст ролика никому не нужен: YouTube о нём не спрашиваем.
    if (_isAsked || _picked == TranscriptStyle.code && _moves(context)) return;
    _isAsked = true;
    unawaited(_load());
  }

  /// Выбранный вид. Если код не пошёл, вместо него полотно.
  TranscriptStyle get _picked {
    final style = _services.settings.transcriptStyle;
    return style.isOffered ? style : TranscriptStyle.sheet;
  }

  /// YouTube назвал срок. В свёрнутом приложении не спрашиваем: ждём, пока его откроют.
  void _askAgain() {
    _isAsked = false;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) _changed();
  }

  Future<void> _load() async {
    final id = _videoId!;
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
      _canRetry = error is! Unavailable;
      if (error is TooMany) _again = Timer(error.wait, _askAgain);
      _problem = switch (error) {
        TooMany() => error.message,
        Unavailable() => 'У этого ролика нет текста',
        _ => 'Текст не загрузился',
      };
    }
    setState(() {});
  }

  /// Код занимает место текста, которого у ролика нет.
  bool _showsCode(BuildContext context) =>
      TranscriptStyle.hasCode &&
      _moves(context) &&
      (_picked == TranscriptStyle.code || _problem != null && (_lines ?? const []).isEmpty);

  /// Живой вид не прочитать вслух, а при «Уменьшении движения» ему нечем быть.
  bool _moves(BuildContext context) {
    final style = _picked,
        isStill = MediaQuery.disableAnimationsOf(context),
        isRead = MediaQuery.accessibleNavigationOf(context);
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
      final look = Look.of(context), isCode = _showsCode(context), style = isCode ? TranscriptStyle.code : _picked;
      final lines = isCode ? const <SpokenLine>[] : _voiced ?? _lines ?? const <SpokenLine>[];
      final isLiving = isCode || _moves(context) && lines.isNotEmpty;
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.isStage ? 0 : 12),
        child: ColoredBox(
          color: isLiving && widget.isBare
              ? Colors.transparent
              : widget.isStage
              ? look.background
              : look.chip,
          child: Stack(
            children: [
              Positioned.fill(
                child: lines.isEmpty && !isCode
                    ? Center(child: _note(look))
                    : isLiving
                    ? LivingWords(
                        key: ValueKey(style),
                        style: style,
                        lines: lines,
                        playback: _playback,
                        isStage: widget.isStage,
                        isUnder: widget.isBare,
                        isCovered: widget.isCovered,
                        onToggle: widget.onToggle,
                        origin: _services.voiceWords?.origin,
                        onFailed: () => _failed(style),
                        onMeasured: (pace) => _frames.value = pace.text,
                      )
                    : SpokenList(lines: lines, playback: _playback, origin: _services.voiceWords?.origin),
              ),
              if (isCode && _picked != TranscriptStyle.code)
                Positioned(left: 8, right: 8, bottom: 8, child: _badge(look)),
              if (isLiving && _services.settings.showsFrames)
                Positioned(
                  left: 10,
                  top: 8,
                  child: ValueListenableBuilder(
                    valueListenable: _frames,
                    builder: (_, text, _) => Text(text, style: TextStyle(fontSize: 12, color: look.primary)),
                  ),
                ),
              if (!widget.isBare)
                Positioned(
                  top: 4,
                  right: 4,
                  child: _buttons(look, isLiving || _picked == TranscriptStyle.calm ? _picked : null),
                ),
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
            TranscriptStyle.flight => Icons.landscape,
            TranscriptStyle.sea => Icons.auto_awesome,
            TranscriptStyle.wall => Icons.format_align_justify,
            TranscriptStyle.code => Icons.code,
            TranscriptStyle.calm => Icons.notes,
            _ => Icons.waves,
          },
          'Вид стенограммы: ${style.title}',
          () => _services.settings.pick(words: style.next, isScope: false),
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
          child: Icon(icon, size: widget.isStage ? 18 : 14.4, color: look.accent),
        ),
      ),
    );
  }

  void _failed(TranscriptStyle style) {
    switch (style) {
      case TranscriptStyle.code:
        TranscriptStyle.hasCode = false;
      case TranscriptStyle.flight:
        TranscriptStyle.hasFlight = false;
      case _:
        _isRefused = true;
    }
    setState(() {});
    _changed();
  }

  /// Почему вместо текста бежит код.
  Widget _badge(Look look) => Center(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: look.background.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
      ),
      child: _note(look, size: 12),
    ),
  );

  Widget _note(Look look, {double size = 15}) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 16, vertical: size < 15 ? 8 : 16),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        if (_problem == null) SizedBox.square(dimension: 20, child: CircularProgressIndicator(color: look.accent)),
        Flexible(
          child: Text(
            _problem ?? 'Загружаю текст',
            style: TextStyle(fontSize: size, color: look.secondary),
          ),
        ),
        if (_problem != null && _canRetry && !widget.isBare)
          Press(
            squeezes: false,
            onTap: _load,
            child: Text(
              'Повторить',
              style: TextStyle(fontSize: size, fontWeight: FontWeight.w600, color: look.accent),
            ),
          ),
      ],
    ),
  );
}
