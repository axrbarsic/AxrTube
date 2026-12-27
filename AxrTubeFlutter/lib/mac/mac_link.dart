import 'package:flutter/services.dart';

/// Что приносит система Mac: перетащенные в окно и открытые из Finder файлы и ссылки magnet.
class MacLink {
  const MacLink();

  static const _gifts = EventChannel('axrtube/gifts');
  static const _channel = MethodChannel('axrtube/device');

  /// Путь к файлу или ссылка.
  Stream<String> get gifts => _gifts.receiveBroadcastStream().map((text) => text as String);

  /// Системное окно выбора; `null` — передумали.
  Future<String?> pick() => _channel.invokeMethod('pickFilm');

  /// Закрыть этот процесс вместе с приложением.
  Future<void> closeWithUs(int process) => _channel.invokeMethod('child', process);
}
