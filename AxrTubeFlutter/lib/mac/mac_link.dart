import 'dart:io';

import 'package:flutter/services.dart';

/// Что приносит система Mac: перетащенные в окно и открытые из Finder файлы, ссылки magnet, полный экран.
class MacLink {
  const MacLink();

  static const _gifts = EventChannel('axrtube/gifts');
  static const _wide = EventChannel('axrtube/window/wide');
  static const _device = MethodChannel('axrtube/device');
  static const _window = MethodChannel('axrtube/window');

  /// Путь к файлу или ссылка.
  Stream<String> get gifts => _gifts.receiveBroadcastStream().map((text) => text as String);

  /// Окно занимает весь экран.
  Stream<bool> get wide => _wide.receiveBroadcastStream().map((isWide) => isWide == true);

  /// Кнопки окна, меню и системные окошки под стать теме.
  Future<void> setDark({required bool isOn}) => _window.invokeMethod('dark', isOn);
  Future<void> setWide({required bool isOn}) => _window.invokeMethod('wide', isOn);

  /// Системное окно выбора; `null` — передумали.
  Future<Map<Object?, Object?>?> pick() async {
    final path = await _device.invokeMethod<String>('pickFilm');
    if (path == null) return null;
    final file = File(path);
    return {'uri': '${file.uri}', 'name': file.uri.pathSegments.last, 'size': await file.length()};
  }

  /// Закрыть этот процесс вместе с приложением.
  Future<void> closeWithUs(int process) => _device.invokeMethod('child', process);
}
