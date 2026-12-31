import 'dart:async';

import 'package:flutter/material.dart';

import '../dub/dub_note.dart';
import '../look/look.dart';
import '../torrents/pulse_note.dart';
import '../torrents/pulse_watch.dart';
import '../transcript/captions_model.dart';
import '../watch/end_cards.dart';
import '../look/native_view.dart';
import 'combat_deck.dart';
import 'end_cards_layer.dart';
import 'playback.dart';
import 'playback_stats.dart';
import 'player_controls.dart';
import 'receiver_button.dart';
import 'stage_gestures.dart';
import 'stage_notes.dart';
import 'touch.dart';

/// Видео и всё, что поверх него.
class Stage extends StatefulWidget {
  const Stage({
    required this.playback,
    required this.hands,
    required this.actions,
    required this.captions,
    required this.endCards,
    required this.stats,
    required this.isCovered,
    required this.onDrag,
    this.pulse,
    super.key,
  });

  final Playback playback;
  final StageHands hands;
  final StageActions actions;
  final CaptionsModel captions;
  final EndCardsModel endCards;
  final PlaybackStats stats;

  /// Чего ждёт фильм из раздачи.
  final PulseWatch? pulse;

  /// Поверх раскрыта стенограмма на весь экран.
  final bool isCovered;
  final ValueChanged<double> onDrag;

  @override
  State<Stage> createState() => _StageState();
}

class _StageState extends State<Stage> {
  int? _hint;
  int _hints = 0;

  Future<void> _showHint(int seconds) async {
    final round = ++_hints;
    setState(() => _hint = seconds);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted && round == _hints) setState(() => _hint = null);
  }

  @override
  Widget build(BuildContext context) {
    final playback = widget.playback, hands = widget.hands, captions = widget.captions;
    return ListenableBuilder(
      listenable: Listenable.merge([playback, playback.state, hands, captions, widget.endCards, widget.stats]),
      builder: (context, _) {
        final state = playback.state.value, isCombat = playback.settings.combatMode;
        final isBusy = playback.isOpening || state.isLoading;
        final caption = captions.at(state.position), cards = widget.endCards.at(state.position);
        return ColoredBox(
          color: isCombat ? Look.of(context).background : Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (playback.showsPicture)
                Center(
                  child: AspectRatio(
                    aspectRatio: state.picture!.aspect,
                    child: NativeView.video(state.picture!.texture),
                  ),
                )
              else if (!isCombat && !playback.isFilm)
                SoundCover(playback: playback),
              if (widget.actions.click case final click?)
                GestureDetector(behavior: HitTestBehavior.opaque, onTap: click, child: const SizedBox.expand())
              else
                StageGestures(
                  playback: playback,
                  hands: hands,
                  onSeek: _showHint,
                  onDrag: widget.onDrag,
                  onSwipe: ({required isDown}) => isDown ? widget.actions.minimize() : widget.actions.expand(),
                ),
              if (isCombat) CombatDeck(playback: playback, hands: hands, isCovered: widget.isCovered),
              if (isBusy && !isCombat && playback.problem == null)
                if (widget.pulse case final pulse? when pulse.isOn)
                  PulseNote(pulse)
                else
                  LoadingNote(text: playback.isRepairing ? 'Ждём сеть…' : null),
              DubNote(isLowered: isCombat || hands.areControlsVisible),
              if (hands.isHurrying) const HurryBadge(),
              if (caption != null) CaptionLine(caption, isRaised: hands.areControlsVisible),
              IgnorePointer(
                ignoring: !hands.areControlsVisible,
                child: AnimatedOpacity(
                  opacity: hands.areControlsVisible ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: PlayerControls(
                    playback: playback,
                    hands: hands,
                    actions: widget.actions,
                    captionsOn: captions.tracks.isEmpty ? null : captions.selected != null,
                    dimming: isCombat ? 0.82 : 0.45,
                  ),
                ),
              ),
              if (playback.problem == null) ReceiverNote(playback: playback),
              if (playback.problem != null) ProblemNote(playback: playback),
              SponsorOffer(playback: playback),
              if (cards.isNotEmpty) EndCardsLayer(cards: cards, onOpen: (video) => unawaited(playback.open(video))),
              if (widget.stats.isShown) StatsPanel(rows: widget.stats.rows),
              if (_hint case final seconds?) SeekHint(seconds),
            ],
          ),
        );
      },
    );
  }
}
