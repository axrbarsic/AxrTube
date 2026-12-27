import 'dart:async';

import 'package:flutter/widgets.dart';

import '../app/services.dart';
import '../look/press.dart';
import '../look/touch.dart';
import 'axr_mark.dart';
import 'tv_link.dart';

/// Телевизор, на котором открыт AxrTube. Пока его рядом нет, нет и кнопки.
class TvButton extends StatelessWidget {
  const TvButton({required this.color, this.side = 44, this.picksUp = false, super.key});

  final Color color;
  final double side;

  /// Кнопка вне плеера: если телевизор занят, берём пульт, а не прерываем его ролик.
  final bool picksUp;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), tv = services.tv;
    return ListenableBuilder(
      listenable: services.tvSigns,
      builder: (_, _) {
        if (!tv.isOn && !services.hasTv) return const SizedBox.shrink();
        return Press(
          label: tv.isOn ? 'AXR Link: вернуть с телевизора' : 'AXR Link: на телевизор',
          squeezes: false,
          touch: Touch.act,
          onTap: () => unawaited(services.turnTv(picksUp: picksUp)),
          child: SizedBox.square(
            dimension: side,
            child: Center(
              child: AxrMark(color: color, isOn: tv.isOn, height: side * 0.57),
            ),
          ),
        );
      },
    );
  }
}
