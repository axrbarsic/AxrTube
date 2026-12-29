import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../torrents/rqbit_host.dart';
import '../youtube/errors.dart';

/// Что для фильмов умеет только сама система iPhone.
class IphoneLink {
  const IphoneLink();

  static const _channel = MethodChannel('axrtube/iphone');

  /// Войти в маленькую сеть телевизора. В ответе адрес телевизора в ней.
  Future<String> join(String name, String secret) async =>
      (await _ask<String>('join', {'name': name, 'secret': secret}))!;
  Future<void> leave() => _ask('leave');

  /// Не гасить экран. Причин бывает несколько сразу, и каждая отпускает экран за себя.
  Future<void> hold(String why, {required bool isNeeded}) => _ask('hold', {'why': why, 'on': isNeeded});

  /// Долгое дело, которое iOS разрешает закончить и в свёрнутом приложении: сама показывает, сколько осталось.
  Future<void> work(String title, String detail, double part) =>
      _ask('work', {'title': title, 'detail': detail, 'part': part});
  Future<void> rest() => _ask('rest');

  static Future<T?> _ask<T>(String what, [Object? about]) async {
    try {
      return await _channel.invokeMethod<T>(what, about);
    } on PlatformException catch (error) {
      throw Unavailable(error.message ?? 'iPhone не ответил');
    }
  }
}

/// Движок торрентов внутри приложения: чужие программы iPhone не запускает.
class RqbitInside extends RqbitHost {
  RqbitInside(this._films, this._state);

  static const _channel = MethodChannel('axrtube/engine');

  /// Телефон отдаёт понемногу и только пока качает сам.
  static const _upload = 256 << 10;

  final Directory _films, _state;

  @override
  bool get isPhone => true;

  @override
  bool get hasWork => _state.existsSync() && _state.listSync().any((file) => file.path.endsWith('.torrent'));

  @override
  Future<void> start(int port, String pass, String net) async {
    _films.createSync(recursive: true);
    _state.createSync(recursive: true);
    await _channel.invokeMethod<void>('start', {
      'films': _films.path,
      'state': _state.path,
      'port': port,
      'pass': pass,
      'upload': _upload,
      'net': net,
    });
  }

  @override
  void stop() => unawaited(_channel.invokeMethod<void>('stop'));
}
