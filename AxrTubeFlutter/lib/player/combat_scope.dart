import 'package:flutter/material.dart';

import '../app/services.dart';
import '../effects/beam_view.dart';
import '../effects/effect_view.dart';
import '../effects/scope_style.dart';
import '../look/look.dart';
import 'playback.dart';

/// Живой осциллограф. Вид выбирается в настройках или кнопкой над ним: туман, другая живая картинка или луч.
class CombatScope extends StatefulWidget {
  const CombatScope({required this.playback, required this.isCovered, super.key});

  final Playback playback;

  /// Поверх раскрыта стенограмма: осциллографа не видно, рисовать его незачем.
  final bool isCovered;

  @override
  State<CombatScope> createState() => _CombatScopeState();
}

class _CombatScopeState extends State<CombatScope> {
  final _frames = ValueNotifier('');

  /// Этот вид телефону не по силам: вместо него луч.
  ScopeStyle? _failed;

  @override
  void dispose() {
    _frames.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = Scope.of(context).settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => _scope(context, settings.scopeStyle, showsFrames: settings.showsFrames),
    );
  }

  Widget _scope(BuildContext context, ScopeStyle style, {required bool showsFrames}) {
    final look = Look.of(context), playback = widget.playback, isWaiting = playback.isOpening;
    final isPlaying = playback.state.value.isPlaying && !isWaiting;
    final isBeam = style == ScopeStyle.beam || style == _failed;
    return Semantics(
      label: isWaiting ? 'Подключение…' : 'Осциллограф звука',
      excludeSemantics: true,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(14)),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: look.divider),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!widget.isCovered)
              isBeam
                  ? BeamView(sound: playback.player.scope, isPlaying: isPlaying)
                  : EffectView(
                      key: ValueKey(style),
                      kind: style.name,
                      isPlaying: isPlaying,
                      onFailed: () => setState(() => _failed = style),
                      onMeasured: (pace) => _frames.value =
                          '${pace.rate} к/с из ${pace.granted}, чёткость ${pace.scale.toStringAsFixed(1)}',
                    ),
            if (isWaiting) Center(child: _waiting(look)),
            if (showsFrames && !isBeam)
              Positioned(
                left: 10,
                top: 6,
                child: ValueListenableBuilder(
                  valueListenable: _frames,
                  builder: (_, text, _) => Text(text, style: TextStyle(fontSize: 12, color: look.secondary)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _waiting(Look look) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 10,
    children: [
      SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: look.accent)),
      Text(
        'Подключение…',
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: look.secondary),
      ),
    ],
  );
}
