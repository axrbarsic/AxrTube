import 'package:flutter/material.dart';

import '../feed/wording.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch_room.dart';
import '../look/touch.dart';
import 'combat_readouts.dart';
import 'combat_scope.dart';
import 'playback.dart';
import 'seek_bar.dart';
import 'skip_button.dart';
import 'touch.dart';

/// Экран боевого режима на месте видео: осциллограф, расход и кнопки в цветах темы.
class CombatDeck extends StatelessWidget {
  const CombatDeck({required this.playback, required this.hands, required this.isCovered, super.key});

  /// Высота к ширине. Картинки нет, поэтому экран выше обычных 9:16.
  static const portraitRatio = 1.02;

  /// Высота, если экран невысокий: осциллограф чуть ниже, цифры и кнопки те же.
  static const tightHeight = 385.0;

  final Playback playback;
  final StageHands hands;

  /// Поверх раскрыта стенограмма: осциллографа не видно, рисовать его незачем.
  final bool isCovered;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    // Поверх тех же мест встают обычные кнопки плеера.
    ignoring: hands.areControlsVisible,
    child: LayoutBuilder(
      builder: (context, size) {
        final isWide = size.maxWidth > size.maxHeight * 1.3;
        return TouchRooms(
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 8, 14, isWide ? 10 : SeekBar.above - 4),
            child: Column(
              spacing: 8,
              children: [
                _header(context),
                if (isWide)
                  Expanded(
                    child: Row(
                      spacing: 16,
                      children: [
                        Expanded(child: _scope()),
                        SizedBox(
                          width: size.maxWidth * 0.42,
                          child: CombatReadouts(playback: playback),
                        ),
                      ],
                    ),
                  )
                else ...[
                  Expanded(child: _scope()),
                  CombatReadouts(playback: playback),
                ],
                _transport(context),
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget _header(BuildContext context) {
    final look = Look.of(context);
    return Row(
      children: [
        Expanded(
          child: IgnorePointer(
            child: Row(
              spacing: 6,
              children: [
                Icon(Icons.offline_bolt, size: 18, color: look.accent),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Боевой режим',
                      maxLines: 1,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: look.accent),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        TouchRoom(
          child: Press(
            label: 'Вид осциллографа: ${playback.settings.scopeStyle.title}',
            onTap: () => playback.settings.pick(scope: playback.settings.scopeStyle.next, isScope: true),
            child: Container(
              width: 44,
              height: 32,
              decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(16)),
              child: Icon(Icons.graphic_eq, size: 16.8, color: look.accent),
            ),
          ),
        ),
        const SizedBox(width: 8),
        TouchRoom(
          child: Press(
            label: 'Выключить боевой режим',
            onTap: () => playback.settings.combatMode = false,
            child: Container(
              height: 32,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(16)),
              child: Text(
                'Выключить',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: look.primary),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _scope() => IgnorePointer(
    child: CombatScope(playback: playback, isCovered: isCovered),
  );

  Widget _transport(BuildContext context) {
    final look = Look.of(context), state = playback.state.value;
    // Пока ролик лишь догружается, пауза работает: ждать её человек не должен.
    final isBusy = playback.isOpening;
    Widget clock(String text, TextAlign side) => Expanded(
      child: Text(
        text,
        maxLines: 1,
        textAlign: side,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: look.secondary,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    final place = hands.scrub ?? state.position, left = playback.length - place;
    return Row(
      children: [
        clock(Wording.clock(place), TextAlign.left),
        SkipButton(playback: playback, isForward: false, color: look.primary, size: 36, onTap: hands.hide),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Opacity(
            opacity: isBusy ? 0.35 : 1,
            child: Press(
              label: playLabel(isPlaying: state.isPlaying, isEnded: state.isEnded),
              touch: Touch.act,
              onTap: isBusy && !playback.isRepairing ? null : playback.toggle,
              child: CircleAvatar(
                radius: 28,
                backgroundColor: look.chipSelected,
                child: Icon(
                  playIcon(isPlaying: state.isPlaying, isEnded: state.isEnded),
                  size: 34,
                  color: look.chipSelectedText,
                ),
              ),
            ),
          ),
        ),
        SkipButton(playback: playback, isForward: true, color: look.primary, size: 36, onTap: hands.hide),
        clock(playback.length > Duration.zero && !left.isNegative ? '−${Wording.clock(left)}' : '', TextAlign.right),
      ],
    );
  }
}
