import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../downloads/live_part.dart';
import '../downloads/sound_library.dart';
import '../look/halo.dart';
import '../look/look.dart';
import '../look/touch_room.dart';
import '../look/pictures.dart';
import '../player/playback.dart';
import '../player/player.dart';
import 'video.dart';
import 'wording.dart';

/// Состояние карточки, чей ролик сейчас в плеере.
enum NowPlaying {
  playing('Играет', 'Сейчас играет'),
  onTv('На ТВ', 'На телевизоре'),
  paused('Пауза', 'На паузе');

  const NowPlaying(this.short, this.long);
  final String short, long;

  static NowPlaying? of(Video video, Playback playback) {
    final state = playback.state.value;
    if (playback.current?.id != video.id || state.videoId == video.id && state.isEnded) return null;
    // Загрузка — не пауза: ролик заиграет сам.
    if (!state.isPlaying && !playback.isOpening && !(playback.isWanted && state.isLoading)) return paused;
    return state.receiver?.isApp ?? false ? onTv : playing;
  }
}

/// Полоска просмотренного: на обложках тонкая, в боевом режиме во всю ширину экрана.
class WatchedBar extends StatelessWidget {
  const WatchedBar({required this.part, this.track = const Color(0x59FFFFFF), this.height = 3, super.key});

  final double part, height;
  final Color track;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: ColoredBox(
      color: track,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: part.clamp(0, 1),
          heightFactor: 1,
          child: const ColoredBox(color: Look.played),
        ),
      ),
    ),
  );
}

/// Полоса играющего ролика движется вместе со звуком, остальная карточка не перерисовывается.
class PlayingBar extends StatelessWidget {
  const PlayingBar({required this.playback, this.track = const Color(0x59FFFFFF), this.height = 3, super.key});

  final Playback playback;
  final double height;
  final Color track;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PlayerState>(
    valueListenable: playback.state,
    builder: (_, state, _) {
      final all = playback.length.inMilliseconds;
      final part = all == 0 ? 0.0 : state.position.inMilliseconds / all;
      return WatchedBar(part: part, track: track, height: height);
    },
  );
}

/// «Новое» на карточке ролика, которого в подписках ещё не было.
TextSpan newMark(Look look) => TextSpan(
  text: '● Новое',
  style: TextStyle(fontWeight: FontWeight.bold, color: look.accent),
);

/// Сколько скачано, а у готового слово «Офлайн» и размер.
class SavedBadge extends StatelessWidget {
  const SavedBadge({required this.library, required this.videoId, this.isShort = false, super.key});

  final SoundLibrary library;
  final String videoId;

  /// Без слова «Офлайн»: зелёная галочка говорит то же самое.
  final bool isShort;

  /// Имя канала важнее: пометка сжимается, если вместе они не помещаются в [width].
  static bool isTight(BuildContext context, String channel, {required int size, required double width}) {
    final style = DefaultTextStyle.of(context).style, scaler = MediaQuery.textScalerOf(context);
    double wide(String text, FontWeight? weight) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: style.copyWith(fontWeight: weight),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    // Между именем и пометкой 8 точек, значок с отступом занимает 17.
    return wide(channel, null) + wide('Офлайн · ${Wording.bytes(size)}', FontWeight.bold) + 25 > width;
  }

  @override
  Widget build(BuildContext context) => LivePart(library: library, videoId: videoId, builder: _badge);

  Widget _badge(BuildContext context, double? part) {
    if (part == null) return const SizedBox.shrink();
    final percent = (part * 100).floor(), isWaiting = percent == 0;
    final (icon, text) = switch (part) {
      1 => (Icons.check_circle, '${isShort ? '' : 'Офлайн · '}${Wording.bytes(library[videoId]?.size ?? 0)}'),
      _ when isWaiting => (Icons.schedule, 'В очереди'),
      _ => (Icons.arrow_circle_down_outlined, 'Скачано $percent%'),
    };
    final color = isWaiting ? Look.of(context).secondary : Look.cached;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        Icon(icon, size: 14, color: color),
        Halo(
          child: Text(
            text,
            style: TextStyle(color: color, fontWeight: isWaiting ? null : FontWeight.bold),
          ),
        ),
      ],
    );
  }
}

/// Полоса скачивания во всю ширину карточки. Пока ролик качается, она мягко мигает.
class SavingBar extends StatefulWidget {
  const SavingBar({required this.part, super.key});

  final double part;

  @override
  State<SavingBar> createState() => _SavingBarState();
}

class _SavingBarState extends State<SavingBar> with SingleTickerProviderStateMixin {
  late final _calm = Scope.of(context).calm;
  late final _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 700), lowerBound: 0.55)
    ..value = 1;

  @override
  void initState() {
    super.initState();
    _calm.addListener(_follow);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  /// Мигание перерисовывает экран каждый кадр, поэтому во время прокрутки оно замирает.
  void _follow() {
    final isStill = _calm.isBusy || MediaQuery.disableAnimationsOf(context);
    isStill ? _blink.stop() : unawaited(_blink.repeat(reverse: true));
  }

  @override
  void dispose() {
    _calm.removeListener(_follow);
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 6,
    // Без своей картинки мигание заставляло бы рисовать заново всю карточку с обложкой.
    child: RepaintBoundary(
      child: ColoredBox(
        color: Look.of(context).track,
        child: AnimatedFractionallySizedBox(
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOut,
          alignment: Alignment.centerLeft,
          widthFactor: max(widget.part, 0.06),
          child: FadeTransition(
            opacity: _blink,
            child: const ColoredBox(color: Look.cached),
          ),
        ),
      ),
    ),
  );
}

/// Прыгающие столбики: один и тот же знак на карточке и в свёрнутом плеере.
/// На паузе вместо них значок паузы.
class PlayingBars extends StatefulWidget {
  const PlayingBars({required this.state, required this.color, this.height = 16, super.key});

  final NowPlaying state;
  final Color color;
  final double height;

  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController.unbounded(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(PlayingBars old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state) _follow();
  }

  void _follow() {
    final moves = widget.state != NowPlaying.paused && !MediaQuery.disableAnimationsOf(context);
    if (!moves) return _clock.stop();
    if (!_clock.isAnimating) {
      unawaited(_clock.animateTo(_clock.value + 36000, duration: const Duration(hours: 10)));
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.state == NowPlaying.paused
      ? Icon(Icons.pause, size: widget.height * 1.2, color: widget.color)
      : RepaintBoundary(
          child: CustomPaint(
            size: Size(widget.height * 1.1, widget.height),
            painter: _BarsPainter(_clock, widget.color),
          ),
        );
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.clock, this.color) : super(repaint: clock);

  final Animation<double> clock;
  final Color color;

  /// Низ, верх и сколько секунд столбик идёт между ними.
  static const _bars = [(0.30, 0.85, 0.42), (0.95, 0.35, 0.53), (0.40, 1.00, 0.36), (0.75, 0.25, 0.47)];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color, width = size.height * 0.17, step = size.height * 0.31;
    for (final (place, (low, high, pace)) in _bars.indexed) {
      final height = size.height * (low + (high - low) * (1 - cos(clock.value / pace * pi)) / 2);
      final box = Rect.fromLTWH(place * step, size.height - height, width, height);
      canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(width / 2)), paint);
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.color != color;
}

/// Поверх обложки: она темнеет, а посередине горит знак с подписью.
class PlayingCover extends StatelessWidget {
  const PlayingCover({required this.state, required this.isCompact, super.key});

  final NowPlaying state;

  /// В узкой строке подписи не хватает места: остаётся знак.
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return ColoredBox(
      color: const Color(0x73000000),
      child: Center(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: isCompact ? 11 : 16, vertical: isCompact ? 9 : 11),
          decoration: BoxDecoration(color: look.accent, borderRadius: BorderRadius.circular(40)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 9,
            children: [
              PlayingBars(state: state, color: look.background, height: isCompact ? 18 : 22),
              if (!isCompact)
                Text(
                  state.long,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: look.background),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Аватар канала на карточке. Касание открывает канал.
class CardAvatar extends StatelessWidget {
  const CardAvatar({required this.video, required this.size, required this.onTap, super.key});

  final Video video;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final avatars = Scope.of(context).avatars;
    if (video.channelPicture == null) avatars.ask(video.channelId);
    final face = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ListenableBuilder(
        listenable: avatars,
        builder: (_, _) =>
            Avatar(title: video.channel, size: size, link: video.channelPicture ?? avatars[video.channelId]),
      ),
    );
    return onTap == null ? face : TouchRoom(child: face);
  }
}
