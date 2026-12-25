import 'package:flutter/services.dart';

/// Перевод на русский самим iPhone: YouTube об этом не узнаёт и отказать не может.
abstract final class PhoneTranslator {
  static const _channel = MethodChannel('axrtube/translate');

  /// `null`, если язык не подошёл или перевод на телефоне не установлен.
  static Future<List<String>?> translate(String videoId, List<String> texts) =>
      _channel.invokeListMethod<String>('translate', texts);
}
