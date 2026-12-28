import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'web_pane.dart';

/// Браузер системы внутри нашего экрана. Лежит настоящим окном: так работают клавиатура, выделение и подсказка паролей.
class WebView extends StatelessWidget {
  const WebView({required this.pane, super.key});

  static const _type = 'axrtube/web';

  final WebPane pane;

  @override
  Widget build(BuildContext context) => PlatformViewLink(
    viewType: _type,
    surfaceFactory: (_, controller) => AndroidViewSurface(
      controller: controller as AndroidViewController,
      hitTestBehavior: PlatformViewHitTestBehavior.opaque,
      gestureRecognizers: const {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
    ),
    onCreatePlatformView: (params) {
      pane.born(params.id);
      return PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: _type,
          layoutDirection: TextDirection.ltr,
          creationParams: pane.about,
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        )
        ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
        ..create();
    },
  );
}
