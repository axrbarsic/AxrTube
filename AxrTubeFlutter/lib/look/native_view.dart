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
  const NativeView.video(this.id, {super.key}) : _type = 'axrtube/video', takesTouches = false;

  /// Живой эффект.
  const NativeView.effect(this.id, {this.takesTouches = false, super.key}) : _type = 'axrtube/effect';

  final int id;

  /// Окно само ловит пальцы; на Android касания передаёт экран.
  final bool takesTouches;
  final String _type;

  @override
  Widget build(BuildContext context) => Platform.isIOS
      ? UiKitView(
          key: ValueKey((_type, id)),
          viewType: _type,
          creationParams: id,
          creationParamsCodec: const StandardMessageCodec(),
          hitTestBehavior: takesTouches ? PlatformViewHitTestBehavior.opaque : PlatformViewHitTestBehavior.transparent,
          gestureRecognizers: {if (takesTouches) const Factory(EagerGestureRecognizer.new)},
        )
      : Texture(textureId: id);
}
