import 'package:flutter/material.dart';

import '../app/services.dart';
import '../channel/channel.dart';
import '../cinema/cinema_file.dart';
import '../feed/wording.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../look/touch_room.dart';
import '../tv/tv_button.dart';
import 'playback.dart';
import 'receiver_button.dart';
import 'seek_bar.dart';
import 'skip_button.dart';
import 'touch.dart';

/// Кнопки поверх видео: сверху свернуть и настройки, в центре воспроизведение, внизу время.
class PlayerControls extends StatelessWidget {
  const PlayerControls({
    required this.playback,
    required this.hands,
    required this.actions,
    this.captionsOn,
    this.dimming = 0.45,
    super.key,
  });

  final Playback playback;
  final StageHands hands;
  final StageActions actions;

  /// `null` — у ролика нет субтитров.
  final bool? captionsOn;

  /// Без видео под кнопками лежат крупные цифры: их надо затемнить сильнее.
  final double dimming;

  bool get _isWide => hands.isFullScreen;

  @override
  Widget build(BuildContext context) {
    final safe = _isWide ? MediaQuery.viewPaddingOf(context) : EdgeInsets.zero;
    double side(double inset, double least) => inset > least ? inset : least;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: actions.click ?? hands.toggle,
      onVerticalDragEnd: actions.click != null
          ? null
          : (drag) {
              final speed = drag.primaryVelocity ?? 0;
              if (speed.abs() > 200) speed > 0 ? actions.minimize() : actions.expand();
            },
      child: ColoredBox(
        color: Colors.black.withValues(alpha: dimming),
        child: Padding(
          padding: _isWide
              ? EdgeInsets.fromLTRB(
                  side(safe.left > safe.right ? safe.left : safe.right, 12),
                  side(safe.top, 12),
                  side(safe.left > safe.right ? safe.left : safe.right, 12),
                  side(safe.bottom, 10),
                )
              : const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Listener(
            onPointerDown: (_) => hands.touched(),
            child: TouchRooms(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [_top(context), _centre(), _bottom(context)],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _icon(IconData icon, String label, VoidCallback? action, {double size = 22, double opacity = 1}) => Opacity(
    opacity: opacity,
    child: IconPress(icon, label: label, touch: Touch.act, onTap: action, color: Colors.white, size: size),
  );

  Widget _top(BuildContext context) => Row(
    spacing: 2,
    children: [
      _icon(
        Icons.keyboard_arrow_down,
        _isWide ? 'Выйти из полноэкранного режима' : 'Свернуть',
        actions.minimize,
        size: 32,
      ),
      Expanded(
        child: _isWide
            ? Text(
                playback.current?.title ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
              )
            : const SizedBox.shrink(),
      ),
      const _AutoplaySwitch(),
      const ReceiverButton(color: Colors.white, size: 40),
      const TvButton(color: Colors.white, side: 40),
      if (playback.withPicture && playback.settings.allowsFloating)
        _icon(Icons.picture_in_picture_alt, 'Картинка в картинке', actions.float, size: 20),
      _icon(
        captionsOn ?? false ? Icons.closed_caption : Icons.closed_caption_outlined,
        'Субтитры',
        captionsOn == null ? null : actions.captions,
        opacity: captionsOn == null ? 0.4 : 1,
      ),
      _icon(Icons.settings_outlined, 'Настройки', actions.settings),
    ],
  );

  Widget _centre() {
    final state = playback.state.value, isBusy = playback.isOpening && !playback.isRepairing;
    final hasPrevious = playback.hasPrevious && !isBusy;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: _isWide ? 40 : 18,
      children: [
        _icon(
          Icons.skip_previous,
          'Предыдущее видео',
          hasPrevious ? playback.previous : null,
          size: 34,
          opacity: hasPrevious ? 1 : 0.35,
        ),
        SkipButton(playback: playback, isForward: false, color: Colors.white),
        Visibility.maintain(
          visible: !isBusy && !state.isLoading,
          child: Press(
            label: playLabel(isPlaying: state.isPlaying, isEnded: state.isEnded),
            squeezes: false,
            touch: Touch.act,
            onTap: isBusy ? null : playback.toggle,
            child: Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(color: Color(0x59000000), shape: BoxShape.circle),
              child: Icon(
                playIcon(isPlaying: state.isPlaying, isEnded: state.isEnded),
                size: 46,
                color: Colors.white,
              ),
            ),
          ),
        ),
        SkipButton(playback: playback, isForward: true, color: Colors.white),
        _icon(
          Icons.skip_next,
          'Следующее видео',
          playback.hasNext ? playback.next : null,
          size: 34,
          opacity: playback.hasNext ? 1 : 0.35,
        ),
      ],
    );
  }

  Widget _bottom(BuildContext context) {
    const small = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: Colors.white,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 10),
          child: Row(
            spacing: 8,
            children: [
              Text.rich(
                TextSpan(
                  text: Wording.clock(hands.scrub ?? playback.state.value.position),
                  children: [
                    TextSpan(
                      text: ' / ${Wording.clock(playback.length)}',
                      style: const TextStyle(color: Color(0xB3FFFFFF)),
                    ),
                  ],
                ),
                style: small,
              ),
              if (playback.isFullyLoaded)
                const Row(
                  spacing: 3,
                  children: [
                    Icon(Icons.check_circle, size: 13, color: Look.cached),
                    Text(
                      'В кэше',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Look.cached),
                    ),
                  ],
                ),
              Expanded(
                child: Text(
                  playback.chapter == null ? '' : '• ${playback.chapter!.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
              ),
              _icon(
                _isWide ? Icons.fullscreen_exit : Icons.fullscreen,
                _isWide ? 'Выйти из полноэкранного режима' : 'Во весь экран',
                _isWide ? actions.minimize : actions.expand,
                size: 26,
              ),
            ],
          ),
        ),
        if (_isWide) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SeekBar(playback: playback, hands: hands, isInline: true),
          ),
          Padding(padding: const EdgeInsets.only(top: 6), child: _pills()),
        ] else
          // Вертикально полоса лежит на краю видео и видна всегда, даже без кнопок.
          const SizedBox(height: SeekBar.above),
      ],
    );
  }

  Widget _pills() {
    final rating = actions.rating;
    Widget pill(IconData icon, String label, VoidCallback action, {String? title}) => TouchRoom(
      child: Press(
        label: label,
        squeezes: false,
        touch: Touch.act,
        onTap: action,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: const Color(0x2EFFFFFF), borderRadius: BorderRadius.circular(16)),
          child: Row(
            spacing: 6,
            children: [
              Icon(icon, size: 17, color: Colors.white),
              if (title != null)
                Text(
                  title,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Colors.white),
                ),
            ],
          ),
        ),
      ),
    );
    return Row(
      spacing: 8,
      children: [
        if (!isCinema(playback.current?.id)) ...[
          pill(
            rating == Rating.like ? Icons.thumb_up : Icons.thumb_up_outlined,
            'Нравится',
            () => actions.rate(Rating.like),
            title: playback.page?.likes ?? 'Нравится',
          ),
          pill(
            rating == Rating.dislike ? Icons.thumb_down : Icons.thumb_down_outlined,
            'Не нравится',
            () => actions.rate(Rating.dislike),
          ),
          pill(Icons.comment_outlined, 'Комментарии', actions.comments, title: 'Комментарии'),
          pill(Icons.ios_share, 'Поделиться', actions.share, title: 'Поделиться'),
        ],
        const Spacer(),
        pill(Icons.playlist_play, 'Далее', actions.upNext, title: 'Далее'),
      ],
    );
  }
}

/// Что экран плеера умеет по нажатию кнопок поверх видео.
class StageActions {
  const StageActions({
    required this.minimize,
    required this.expand,
    required this.float,
    required this.captions,
    required this.settings,
    required this.comments,
    required this.share,
    required this.upNext,
    required this.rate,
    required this.rating,
    this.click,
  });

  final VoidCallback minimize, expand, float, captions, settings, comments, share, upNext;

  /// Щелчок мышью по видео. На телефоне мыши нет: касание там показывает кнопки.
  final VoidCallback? click;
  final ValueChanged<Rating> rate;
  final Rating rating;
}

class _AutoplaySwitch extends StatelessWidget {
  const _AutoplaySwitch();

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), settings = services.settings, isOn = settings.autoplay;
    final label = isOn ? 'Автовоспроизведение включено' : 'Автовоспроизведение выключено';
    return Press(
      label: label,
      squeezes: false,
      touch: Touch.choice,
      onTap: () {
        settings.autoplay = !isOn;
        services.toasts.show(isOn ? 'Автовоспроизведение выключено' : 'Автовоспроизведение включено');
      },
      child: SizedBox(
        width: 44,
        height: 40,
        child: Center(
          child: SizedBox(
            width: 34,
            height: 20,
            child: Stack(
              alignment: isOn ? Alignment.centerRight : Alignment.centerLeft,
              children: [
                Center(
                  child: Container(
                    height: 14,
                    decoration: BoxDecoration(color: const Color(0x59FFFFFF), borderRadius: BorderRadius.circular(7)),
                  ),
                ),
                CircleAvatar(
                  radius: 10,
                  backgroundColor: isOn ? Colors.white : const Color(0xFFBFBFBF),
                  child: Icon(isOn ? Icons.play_arrow : Icons.pause, size: 12, color: Colors.black),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
