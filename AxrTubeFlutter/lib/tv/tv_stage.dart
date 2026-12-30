import 'package:flutter/material.dart';

import '../transcript/spoken_view.dart';

/// Боевой режим на телевизоре: звук ролика, а во весь экран та же бегущая стенограмма, что на телефоне.
class TvStage extends StatelessWidget {
  const TvStage({super.key});

  /// Смотрят с дивана: всё, что рассчитано на телефон в руке, крупнее.
  static const _zoom = 1.5;

  @override
  Widget build(BuildContext context) {
    final around = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, area) {
        final size = area.biggest / _zoom;
        return FittedBox(
          child: SizedBox.fromSize(
            size: size,
            child: MediaQuery(
              data: around.copyWith(size: size, devicePixelRatio: around.devicePixelRatio * _zoom),
              child: SpokenView(isStage: true, isBare: true, onToggle: () {}),
            ),
          ),
        );
      },
    );
  }
}
