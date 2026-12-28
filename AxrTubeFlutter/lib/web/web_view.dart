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

  /// Все касания — странице.
  static const _touches = {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)};

  @override
  Widget build(BuildContext context) => defaultTargetPlatform == TargetPlatform.iOS
      ? UiKitView(
          viewType: _type,
          creationParams: pane.about,
          creationParamsCodec: const StandardMessageCodec(),
          gestureRecognizers: _touches,
          onPlatformViewCreated: pane.born,
        )
      : _android();

  Widget _android() => PlatformViewLink(
    viewType: _type,
    surfaceFactory: (_, controller) => AndroidViewSurface(
      controller: controller as AndroidViewController,
      hitTestBehavior: PlatformViewHitTestBehavior.opaque,
      gestureRecognizers: _touches,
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
