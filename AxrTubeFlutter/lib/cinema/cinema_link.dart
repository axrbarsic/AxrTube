import 'package:flutter/services.dart';

import '../youtube/errors.dart';

/// Прямая связь телефона с телевизором и выбор файла. Делает всё это система.
abstract interface class CinemaLink {
  /// `null`, если человек передумал.
  Future<Map<Object?, Object?>?> pick();

  /// Телевизор: имя и пароль его маленькой сети.
  Future<Map<Object?, Object?>> host();

  /// Телевизор: порт и ключ, куда позвонит компьютер.
  Future<Map<Object?, Object?>> door();
  Future<void> unhost();

  /// Телефон: войти в сеть телевизора и открыть ему файл. В ответе адрес, порт и ключ.
  Future<Map<Object?, Object?>> lend(Map<String, Object?> what);
  Future<void> unlend();
}

class SystemCinemaLink implements CinemaLink {
  const SystemCinemaLink();

  static const _channel = MethodChannel('axrtube/film');

  @override
  Future<Map<Object?, Object?>?> pick() => _ask('pick');
  @override
  Future<Map<Object?, Object?>> host() async => (await _ask('host'))!;
  @override
  Future<Map<Object?, Object?>> door() async => (await _ask('door'))!;
  @override
  Future<void> unhost() => _ask('unhost');
  @override
  Future<Map<Object?, Object?>> lend(Map<String, Object?> what) async => (await _ask('lend', what))!;
  @override
  Future<void> unlend() => _ask('unlend');

  static Future<Map<Object?, Object?>?> _ask(String what, [Object? about]) async {
    try {
      return await _channel.invokeMapMethod(what, about);
    } on PlatformException catch (error) {
      throw Unavailable(error.message ?? 'Не получилось открыть файл');
    } on MissingPluginException {
      return null;
    }
  }
}
