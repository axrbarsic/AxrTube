import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../effects/effect_channel.dart';
import '../effects/effect_view.dart';
import '../look/touch.dart';
import '../player/playback.dart';
import 'spoken_transcript.dart';
import 'transcript_style.dart';

/// Живая стенограмма: слова и время рисует видеочип, отсюда идут текст и касания.
/// Короткое касание перематывает, развести или свести пальцы — раскрыть или свернуть.
class LivingWords extends StatefulWidget {
  const LivingWords({
    required this.style,
    required this.lines,
    required this.playback,
    required this.isStage,
    required this.isCovered,
    required this.onToggle,
    required this.onFailed,
    this.isUnder = false,
    this.onMeasured,
    this.origin,
    super.key,
  });

  final TranscriptStyle style;
  final List<SpokenLine> lines;
  final Playback playback;
  final bool isStage;

  /// Рисуется под прозрачным экраном: так на телевизоре.
  final bool isUnder;

  /// Поверх раскрыта сцена: рисовать под ней незачем.
  final bool isCovered;
  final VoidCallback onToggle, onFailed;
  final ValueChanged<EffectPace>? onMeasured;

  /// Где в ролике то, что сказано в этом месте стенограммы.
  final Duration Function(Duration place)? origin;

  @override
  State<LivingWords> createState() => _LivingWordsState();
}

class _LivingWordsState extends State<LivingWords> {
  static const _tapTime = Duration(milliseconds: 300), _tapReach = 10.0;

  Effect? _effect;
  late Duration _place = widget.playback.state.value.position;
  late bool _isPlaying = widget.playback.state.value.isPlaying;

  /// Пальцы на стенограмме: где каждый сейчас.
  final _fingers = <int, Offset>{};
  ({Offset at, Duration time})? _pressed;
  double? _spread;

  /// Полотно в полосе и на весь экран набрано по-разному, остальные виды смотрят на размер сами.
  String get _kind => switch (widget.style) {
    TranscriptStyle.sheet ||
    TranscriptStyle.flight ||
    TranscriptStyle.code when widget.isStage => '${widget.style.name}Stage',
    final style => style.name,
  };

  @override
  void initState() {
    super.initState();
    widget.playback.state.addListener(_moved);
  }

  @override
  void didUpdateWidget(LivingWords old) {
    super.didUpdateWidget(old);
    if (!identical(old.lines, widget.lines)) _tellWords();
  }

  @override
  void dispose() {
    widget.playback.state.removeListener(_moved);
    super.dispose();
  }

  /// На паузе картинка спит. Перемотали — просыпается и показывает новое место.
  void _moved() {
    final state = widget.playback.state.value;
    if (!state.isPlaying && state.position != _place) _effect?.tell(const {});
    _place = state.position;
    if (state.isPlaying != _isPlaying) setState(() => _isPlaying = state.isPlaying);
  }

  void _ready(Effect effect) {
    _effect = effect..onJump = _jump;
    // Место кнопок в углу: текст «Монолита» его обходит.
    effect.tell({
      'corner': Float64List.fromList(widget.isStage ? const [94, 48] : const [74, 38]),
    });
    _tellWords();
  }

  void _tellWords() => _effect?.tell({
    'phrases': [
      for (final line in widget.lines)
        {
          'words': [for (final word in line.words) word.text],
          'starts': Float64List.fromList([for (final word in line.words) word.start.inMicroseconds / 1e6]),
        },
    ],
  });

  void _jump(Duration place) {
    Touch.act();
    unawaited(widget.playback.player.seek(widget.origin?.call(place) ?? place));
  }

  Float64List _spot(Offset at) => Float64List.fromList([at.dx, at.dy]);

  void _down(PointerDownEvent finger) {
    _fingers[finger.pointer] = finger.localPosition;
    if (_fingers.length == 1) {
      _pressed = (at: finger.localPosition, time: finger.timeStamp);
      _effect?.tell({'touch': _spot(finger.localPosition)});
    } else {
      _pressed = null;
      _spread = _fingers.length == 2 ? _gap : null;
    }
  }

  double get _gap => (_fingers.values.first - _fingers.values.last).distance;

  void _move(PointerMoveEvent finger) {
    if (!_fingers.containsKey(finger.pointer)) return;
    _fingers[finger.pointer] = finger.localPosition;
    if (_fingers.length == 1) _effect?.tell({'touch': _spot(finger.localPosition)});
    final start = _spread;
    if (start == null || start <= 0 || _fingers.length != 2) return;
    final scale = _gap / start;
    if (scale <= 1.3 && scale >= 0.75) return;
    // Срабатывает один раз за жест.
    _spread = null;
    if ((scale > 1) != widget.isStage) widget.onToggle();
  }

  void _up(PointerEvent finger, {required bool isTap}) {
    if (_fingers.remove(finger.pointer) == null) return;
    if (_fingers.isNotEmpty) return;
    _spread = null;
    final pressed = _pressed;
    _pressed = null;
    final isShort =
        isTap &&
        pressed != null &&
        finger.timeStamp - pressed.time < _tapTime &&
        (finger.localPosition - pressed.at).distance < _tapReach;
    _effect?.tell({'release': true, if (isShort) 'tap': _spot(finger.localPosition)});
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: (finger) => _up(finger, isTap: true),
    onPointerCancel: (finger) => _up(finger, isTap: false),
    // Забирает касание сразу: иначе страница поехала бы под пальцем.
    child: RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
          EagerGestureRecognizer.new,
          (_) {},
        ),
      },
      child: EffectView(
        kind: _kind,
        isPlaying: _isPlaying,
        isCovered: widget.isCovered,
        takesTouches: true,
        isDirect: widget.isStage,
        isUnder: widget.isUnder,
        onMeasured: widget.onMeasured,
        onFailed: widget.onFailed,
        onReady: _ready,
      ),
    ),
  );
}
