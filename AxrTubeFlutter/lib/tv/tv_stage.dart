import 'package:flutter/material.dart';

import '../app/services.dart';
import '../transcript/spoken_view.dart';
import 'tv_scope.dart';

/// Боевой режим на телевизоре: звук ролика, а во весь экран бегущая стенограмма или осциллограф, как на телефоне.
class TvStage extends StatelessWidget {
  const TvStage({super.key});

  /// Смотрят с дивана: всё, что рассчитано на телефон в руке, крупнее.
  static const _zoom = 1.5;

  @override
  Widget build(BuildContext context) {
    final around = MediaQuery.of(context), settings = Scope.of(context).settings;
    return LayoutBuilder(
      builder: (context, area) {
        final size = area.biggest / _zoom;
        return FittedBox(
          child: SizedBox.fromSize(
            size: size,
            child: MediaQuery(
              data: around.copyWith(size: size, devicePixelRatio: around.devicePixelRatio * _zoom),
              child: ListenableBuilder(
                listenable: settings,
                builder: (_, _) => settings.scopeOnTv
                    ? TvScope(style: settings.scopeStyle)
                    : SpokenView(isStage: true, isBare: true, onToggle: () {}),
              ),
            ),
          ),
        );
      },
    );
  }
}
