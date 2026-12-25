import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'touch_sense.dart';

/// Обычная основа Flutter, которая ещё и слышит, что приложение попросило у телефона.
class SenseBinding extends WidgetsFlutterBinding {
  static void ensureInitialized() => SenseBinding();

  @override
  BinaryMessenger createBinaryMessenger() => _Listening(super.createBinaryMessenger());
}

class _Listening implements BinaryMessenger {
  const _Listening(this._inner);

  final BinaryMessenger _inner;

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    // Эффекты разговаривают с видеочипом постоянно, к нажатиям это не относится.
    if (channel.startsWith('axrtube/') && channel != 'axrtube/effects') TouchSense.acted();
    return _inner.send(channel, message);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) => _inner.setMessageHandler(channel, handler);

  // Так устроен сам Flutter: без этого его часть не примет сообщений.
  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
    // ignore: deprecated_member_use
  ) => _inner.handlePlatformMessage(channel, data, callback);
}
