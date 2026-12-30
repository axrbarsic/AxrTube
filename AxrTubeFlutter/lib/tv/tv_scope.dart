import 'package:flutter/material.dart';

import '../app/services.dart';
import '../effects/beam_view.dart';
import '../effects/effect_view.dart';
import '../effects/scope_style.dart';

/// Осциллограф боевого режима во весь телевизор: туман, волны, рой, импульс или луч.
class TvScope extends StatefulWidget {
  const TvScope({required this.style, super.key});

  final ScopeStyle style;

  @override
  State<TvScope> createState() => _TvScopeState();
}

class _TvScopeState extends State<TvScope> {
  /// Этот вид телевизору не по силам: вместо него луч.
  ScopeStyle? _failed;

  @override
  Widget build(BuildContext context) {
    final playback = Scope.of(context).playback, style = widget.style;
    return ValueListenableBuilder(
      valueListenable: playback.state,
      builder: (context, state, _) {
        final isPlaying = state.isPlaying && !playback.isOpening;
        if (style == ScopeStyle.beam || style == _failed) {
          return ColoredBox(
            color: Colors.black,
            child: BeamView(sound: playback.player.scope, isPlaying: isPlaying),
          );
        }
        return EffectView(
          key: ValueKey(style),
          kind: style.name,
          isPlaying: isPlaying,
          isUnder: true,
          onFailed: () => setState(() => _failed = style),
        );
      },
    );
  }
}
