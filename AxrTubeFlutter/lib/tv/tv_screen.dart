import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../feed/wording.dart';
import '../look/native_view.dart';
import '../player/playback.dart';
import '../player/stage_notes.dart';
import '../torrents/pulse_note.dart';
import 'axr_mark.dart';
import 'full_screen.dart';
import 'tv_badge.dart';
import 'tv_stage.dart';
import 'tv_welcome.dart';

/// Всё приложение на телевизоре: ролик во весь экран, а без него — как им пользоваться. Управляют пультом.
class TvScreen extends StatefulWidget {
  const TvScreen({required this.services, super.key});

  final Services services;

  @override
  State<TvScreen> createState() => _TvScreenState();
}

class _TvScreenState extends State<TvScreen> {
  static const _step = Duration(seconds: 10), _shown = Duration(seconds: 4);

  /// Столько ждём телефон без заставки: иначе до первого ролика телевизор успеет уснуть.
  static const _patience = Duration(minutes: 30);

  late final Playback _playback = widget.services.playback;
  late final FullScreen _full;
  Timer? _hiding, _waiting;
  bool _isAwake = false, _hasBar = false;

  /// Сколько раз подряд повторилась удержанная кнопка.
  int _held = 0;

  /// Двухчасовой фильм по 10 секунд не перемотать: чем дольше держат кнопку, тем шире шаг.
  static Duration _strideOf(int held) =>
      _step *
      (held < 5
          ? 1
          : held < 15
          ? 3
          : 6);

  /// Пока показывали другое, объявление в домашней сети снято: возвращаем его.
  late final _life = AppLifecycleListener(onShow: () => unawaited(widget.services.neighbours?.refresh()));

  @override
  void initState() {
    super.initState();
    _full = FullScreen(_playback, widget.services.device);
    _life;
    _playback.addListener(_changed);
    _playback.state.addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    _hiding?.cancel();
    _waiting?.cancel();
    _full.dispose();
    _life.dispose();
    _playback.removeListener(_changed);
    _playback.state.removeListener(_changed);
    super.dispose();
  }

  /// Пока ролик идёт или телефон вот-вот его пришлёт, заставка телевизора не нужна.
  void _changed() {
    if (_playback.current != null) {
      _waiting?.cancel();
      _waiting = null;
    } else {
      _waiting ??= Timer(_patience, _changed);
    }
    final isAwake = _playback.current == null
        ? _waiting!.isActive
        : _playback.state.value.isPlaying || _playback.isOpening;
    if (isAwake == _isAwake) return;
    _isAwake = isAwake;
    unawaited(widget.services.device.keepScreenOn(isNeeded: isAwake));
  }

  void _showBar() {
    _hiding?.cancel();
    _hiding = Timer(_shown, () => setState(() => _hasBar = false));
    setState(() => _hasBar = true);
  }

  KeyEventResult _pressed(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey, isFirst = event is KeyDownEvent;
    _held = isFirst ? 0 : _held + 1;
    final stride = _strideOf(_playback.length > const Duration(minutes: 20) ? _held : 0);
    final hadStopped = widget.services.tvHost.hasStopped;
    widget.services.tvHost.touch();
    // Человек у экрана: ждём телефон заново.
    _waiting?.cancel();
    _waiting = null;
    _changed();
    if (_playback.current == null) {
      if (!isFirst || !_isOk(key)) return KeyEventResult.ignored;
      unawaited(widget.services.account.isSignedIn ? widget.services.profile.load() : widget.services.account.signIn());
      return KeyEventResult.handled;
    }
    final Future<void>? work;
    if (key == LogicalKeyboardKey.goBack || key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.mediaStop) {
      work = isFirst ? _playback.close() : null;
    } else if (_isOk(key) || key == LogicalKeyboardKey.mediaPlayPause) {
      work = !isFirst
          ? null
          : hadStopped
          ? _playback.next()
          : _playback.problem != null
          ? _playback.retry()
          : _playback.toggle();
    } else if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.mediaRewind) {
      work = _playback.skip(-stride);
    } else if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.mediaFastForward) {
      work = _playback.skip(stride);
    } else if (key == LogicalKeyboardKey.mediaTrackNext) {
      work = isFirst ? _playback.next(why: TurnReason.remote) : null;
    } else if (key == LogicalKeyboardKey.mediaTrackPrevious) {
      work = isFirst ? _playback.previous(why: TurnReason.remote) : null;
    } else if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      // Вверх и вниз перебирают заставки боевого режима.
      if (isFirst && _playback.settings.combatMode) {
        widget.services.toasts.show(widget.services.tvHost.effects.turn(key == LogicalKeyboardKey.arrowUp ? 1 : -1));
        return KeyEventResult.handled;
      }
      work = null;
    } else {
      return KeyEventResult.ignored;
    }
    if (work != null) unawaited(work);
    _showBar();
    return KeyEventResult.handled;
  }

  static bool _isOk(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.select || key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space;

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: _pressed,
    // Под прозрачным местом чёрный экран или живой эффект: его рисует не Flutter.
    child: Material(
      type: MaterialType.transparency,
      child: ListenableBuilder(
        listenable: Listenable.merge([_playback, _playback.state]),
        builder: (context, _) {
          final state = _playback.state.value;
          if (_playback.current == null) {
            return ColoredBox(
              color: Colors.black,
              child: TvWelcome(services: widget.services),
            );
          }
          return Stack(
            fit: StackFit.expand,
            children: [
              if (_playback.showsPicture)
                Center(
                  child: AspectRatio(
                    aspectRatio: state.picture!.aspect,
                    child: NativeView.video(state.picture!.texture),
                  ),
                )
              else if (_playback.settings.combatMode)
                const TvStage()
              else
                SoundCover(playback: _playback),
              if ((_playback.isOpening || state.isLoading) && _playback.problem == null)
                if (widget.services.pulse case final pulse? when pulse.isOn)
                  PulseNote(pulse)
                else
                  LoadingNote(text: _playback.isRepairing ? 'Ждём сеть…' : null),
              if (widget.services.tvHost.voice case final voice?) TvBadge(voice.talks, voice.isLost),
              if (_playback.problem != null) ProblemNote(playback: _playback),
              if (widget.services.tvHost.hasStopped && state.isEnded)
                const Center(
                  child: Text(
                    'Вы ещё смотрите? Нажмите OK, чтобы продолжить',
                    style: TextStyle(fontSize: 24, color: Colors.white),
                  ),
                ),
              if (_hasBar || !state.isPlaying && !_playback.isOpening) TvBar(playback: _playback),
            ],
          );
        },
      ),
    ),
  );
}

/// Название, место и длина. По краям запас: часть телевизоров их срезает.
class TvBar extends StatelessWidget {
  const TvBar({required this.playback, super.key});

  final Playback playback;

  @override
  Widget build(BuildContext context) {
    final state = playback.state.value, length = playback.length;
    final part = length > Duration.zero ? (state.position.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0) : 0.0;
    const small = TextStyle(fontSize: 14, color: Colors.white70, fontFeatures: [FontFeature.tabularFigures()]);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        padding: const EdgeInsets.fromLTRB(48, 40, 48, 30),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Color(0xE6000000)],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              spacing: 16,
              children: [
                const AxrMark(color: Colors.white, isOn: true, height: 32),
                Expanded(
                  child: Text(
                    playback.current?.title ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: Colors.white),
                  ),
                ),
              ],
            ),
            LinearProgressIndicator(value: part, minHeight: 4, color: AxrMark.red, backgroundColor: Colors.white24),
            Row(
              children: [
                Icon(state.isPlaying ? Icons.play_arrow : Icons.pause, size: 20, color: Colors.white),
                const SizedBox(width: 6),
                Text('${Wording.clock(state.position)} / ${Wording.clock(length)}', style: small),
                const SizedBox(width: 24),
                Expanded(
                  child: Text(
                    playback.current?.channel ?? '',
                    maxLines: 1,
                    textAlign: TextAlign.right,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
