import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Картинка, которую рисует не Flutter. Android отдаёт её текстурой, а на iPhone это готовое окно системы:
/// только так видео умеет уходить в окошко, а эффекты идут на 120 кадрах.
class NativeView extends StatelessWidget {
  /// Видео играющего ролика.
  const NativeView.video(this.id, {super.key}) : _type = 'axrtube/video', takesTouches = false, isDirect = false;

  /// Живой эффект.
  const NativeView.effect(this.id, {this.takesTouches = false, this.isDirect = false, super.key})
    : _type = 'axrtube/effect';

  final int id;

  /// Окно само ловит пальцы; на Android касания передаёт экран.
  final bool takesTouches;

  /// Android: окно лежит прямо на экране телефона, а не вставлено картинкой.
  final bool isDirect;
  final String _type;

  @override
  Widget build(BuildContext context) => defaultTargetPlatform == TargetPlatform.macOS
      ? AppKitView(
          key: ValueKey((_type, id)),
          viewType: _type,
          creationParams: id,
          creationParamsCodec: const StandardMessageCodec(),
          hitTestBehavior: PlatformViewHitTestBehavior.transparent,
        )
      : Platform.isIOS
      ? UiKitView(
          key: ValueKey((_type, id)),
          viewType: _type,
          creationParams: id,
          creationParamsCodec: const StandardMessageCodec(),
          hitTestBehavior: takesTouches ? PlatformViewHitTestBehavior.opaque : PlatformViewHitTestBehavior.transparent,
          gestureRecognizers: {if (takesTouches) const Factory(EagerGestureRecognizer.new)},
        )
      : isDirect
      ? _window()
      : Texture(textureId: id);

  Widget _window() => PlatformViewLink(
    key: ValueKey((_type, id)),
    viewType: _type,
    surfaceFactory: (_, controller) => AndroidViewSurface(
      controller: controller as AndroidViewController,
      hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      gestureRecognizers: const {},
    ),
    onCreatePlatformView: (params) =>
        PlatformViewsService.initExpensiveAndroidView(
            id: params.id,
            viewType: _type,
            layoutDirection: TextDirection.ltr,
            creationParams: id,
            creationParamsCodec: const StandardMessageCodec(),
          )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create(),
  );
}
