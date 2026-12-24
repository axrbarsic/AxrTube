import 'package:flutter/material.dart';

import '../app/look.dart';
import '../feed/wording.dart';
import 'playback.dart';

/// Полоса ролика: красное прослушано, синее загружено. Перематывает, когда палец отпущен.
class SeekBar extends StatefulWidget {
  const SeekBar({required this.playback, super.key});

  final Playback playback;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _dragged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.playback.state,
    builder: (context, state, _) {
      final all = widget.playback.length.inMilliseconds.toDouble();
      double part(Duration time) => all <= 0 ? 0 : time.inMilliseconds.clamp(0, all).toDouble();
      final place = _dragged ?? part(state.position);
      return Column(
        children: [
          SliderTheme(
            data: const SliderThemeData(
              trackHeight: 5,
              activeTrackColor: Look.watched,
              secondaryActiveTrackColor: Look.loaded,
              inactiveTrackColor: Color(0x44FFFFFF),
              thumbColor: Look.watched,
              padding: EdgeInsets.symmetric(vertical: 12),
            ),
            child: Slider(
              max: all <= 0 ? 1 : all,
              value: place,
              secondaryTrackValue: part(state.buffered),
              onChanged: all <= 0 ? null : (value) => setState(() => _dragged = value),
              onChangeEnd: (value) async {
                await widget.playback.player.seek(Duration(milliseconds: value.round()));
                if (mounted) setState(() => _dragged = null);
              },
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(Wording.clock(Duration(milliseconds: place.round()))),
              Text(Wording.clock(widget.playback.length)),
            ],
          ),
        ],
      );
    },
  );
}
