import 'package:flutter/material.dart';

import '../app/services.dart';
import '../effects/waves_view.dart';
import '../feed/wording.dart';
import '../look/look.dart';
import '../look/press.dart';
import 'combat_readouts.dart';
import 'playback.dart';
import 'seek_bar.dart';
import 'skip_button.dart';
import 'touch.dart';

/// Экран боевого режима на месте видео: осциллограф, расход и кнопки в цветах темы.
class CombatDeck extends StatelessWidget {
  const CombatDeck({required this.playback, required this.hands, required this.isCovered, super.key});

  /// Высота к ширине. Картинки нет, поэтому экран выше обычных 9:16.
  static const portraitRatio = 1.02;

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
        return Padding(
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
                Icon(Icons.offline_bolt, size: 20, color: look.accent),
                Text(
                  'Боевой режим',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: look.accent),
                ),
              ],
            ),
          ),
        ),
        Press(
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
      ],
    );
  }

  Widget _scope() => IgnorePointer(
    child: _Scope(playback: playback, isCovered: isCovered),
  );

  Widget _transport(BuildContext context) {
    final look = Look.of(context), state = playback.state.value;
    final isBusy = playback.isOpening || state.isLoading;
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
        SkipButton(playback: playback, isForward: false, color: look.primary, size: 34, onTap: hands.hide),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Opacity(
            opacity: isBusy ? 0.35 : 1,
            child: Press(
              label: playLabel(isPlaying: state.isPlaying, isEnded: state.isEnded),
              onTap: isBusy ? null : playback.toggle,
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
        SkipButton(playback: playback, isForward: true, color: look.primary, size: 34, onTap: hands.hide),
        clock(playback.length > Duration.zero && !left.isNegative ? '−${Wording.clock(left)}' : '', TextAlign.right),
      ],
    );
  }
}

/// «Волны 3D» под звук и, если включено, счётчик кадров.
class _Scope extends StatefulWidget {
  const _Scope({required this.playback, required this.isCovered});

  final Playback playback;
  final bool isCovered;

  @override
  State<_Scope> createState() => _ScopeState();
}

class _ScopeState extends State<_Scope> {
  final _frames = ValueNotifier('');

  @override
  void dispose() {
    _frames.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playback = widget.playback, look = Look.of(context), showsFrames = Scope.of(context).settings.showsFrames;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!widget.isCovered)
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: WavesView(
              sound: playback.player.spectrum,
              isPlaying: playback.state.value.isPlaying,
              onFrames: showsFrames
                  ? (shown, late, rate, sharpness) => _frames.value =
                        '$shown к/с из ${rate.round()}, опоздало $late, чёткость ${(sharpness * 100).round()} %'
                  : null,
            ),
          ),
        if (playback.isOpening)
          Center(
            child: Text('Подключение…', style: TextStyle(fontSize: 15, color: look.secondary)),
          ),
        if (showsFrames)
          Align(
            alignment: Alignment.topLeft,
            child: ValueListenableBuilder(
              valueListenable: _frames,
              builder: (_, text, _) => Text(text, style: TextStyle(fontSize: 12, color: look.secondary)),
            ),
          ),
      ],
    );
  }
}
