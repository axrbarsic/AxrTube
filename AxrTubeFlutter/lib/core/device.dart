import 'dart:io';

import 'package:flutter/services.dart';

enum VoiceState { listening, denied, finished, failed }

/// Что расслышал микрофон.
typedef VoiceNews = ({String? text, VoiceState? state});

/// То, что знает только система телефона.
abstract interface class Device {
  Future<String> folder();

  /// Приложение открыто на телевизоре.
  Future<bool> isTelevision();

  /// Не гасить экран и не включать заставку.
  Future<void> keepScreenOn({required bool isNeeded});

  /// Вывести приложение на экран телевизора поверх заставки.
  Future<void> comeForward();
  Future<int> freeSpace();

  /// Папка, из которой система разрешает запускать свои программы; есть только у Android.
  Future<String?> programs();

  /// Сколько места приложение занимает на диске вместе с самим собой и сколько из него фильмы.
  /// `null` — на этом устройстве не меряем.
  Future<({int total, int films})?> footprint();

  /// Безлимитная сеть: обычно домашний Wi-Fi.
  Future<bool> isUnmetered();

  /// Имя туннеля VPN, через который сейчас идёт интернет приложения; `null` — VPN выключен или нас обходит.
  Future<String?> tunnel();

  /// Через что телефон в сети: имена интерфейсов. Меняется вместе с Wi-Fi, сотовой связью и VPN.
  Future<String> network();
  Future<String?> readSecret(String name);
  Future<void> writeSecret(String name, String? value);

  /// Идёт закачка: свёрнутое приложение усыплять нельзя.
  Future<void> keepAlive({required bool isNeeded});
  Future<void> openPage(Uri page);

  /// Системное окно установки: файл приложения уже скачан. Есть только у Android.
  Future<void> install(String path);

  /// Сбой, которым кончился прошлый запуск; `null` — всё было хорошо.
  Future<List<({int at, String reason})>> exits({required int after});

  /// Как приложение закрывали: шаги, записанные без интерфейса. Прочитанное больше не вернётся.
  Future<List<String>> farewells();
  Future<void> shareFiles(List<String> paths);

  /// Системное окно «Поделиться».
  Future<void> share(String text);

  /// Текст в файл: место выбирает человек. `false`, если он передумал.
  Future<bool> save(String text, {required String name, required String type});
  Future<String> sha256(String text);

  /// Какой формы окошко открыть, если человек уйдёт из приложения; `null` — никакого.
  Future<void> allowFloating(double? aspect);

  /// Сворачивает видео в окошко; `false`, если сейчас нельзя.
  Future<bool> float();

  /// Приложение свёрнуто в окошко или вернулось на весь экран.
  Stream<bool> get floating;

  /// Слушает микрофон, пока на поток подписаны.
  Stream<VoiceNews> voice();

  /// Ссылки из «Поделиться» других приложений.
  Stream<String> get links;
}

class SystemDevice implements Device {
  static const _channel = MethodChannel('axrtube/device');
  static const _voice = EventChannel('axrtube/voice');
  static const _links = EventChannel('axrtube/links');
  static const _floating = EventChannel('axrtube/floating');

  @override
  Future<String> folder() async => (await _channel.invokeMethod<String>('folder'))!;
  @override
  Future<bool> isTelevision() async =>
      Platform.isAndroid && (await _channel.invokeMethod<bool>('isTelevision') ?? false);
  @override
  Future<String?> programs() => _channel.invokeMethod('programs');
  @override
  Future<void> keepScreenOn({required bool isNeeded}) => _channel.invokeMethod('keepScreenOn', isNeeded);
  @override
  Future<void> comeForward() => _channel.invokeMethod('comeForward');
  @override
  Future<int> freeSpace() async => await _channel.invokeMethod<int>('freeSpace') ?? 0;
  @override
  Future<({int total, int films})?> footprint() async {
    final about = await _channel.invokeMapMethod<String, int>('footprint');
    return about == null ? null : (total: about['total'] ?? 0, films: about['films'] ?? 0);
  }

  @override
  Future<bool> isUnmetered() async => await _channel.invokeMethod<bool>('isUnmetered') ?? false;
  @override
  Future<String?> tunnel() => _channel.invokeMethod<String>('tunnel');
  @override
  Future<String> network() async => ([for (final one in await NetworkInterface.list()) one.name]..sort()).join(' ');
  @override
  Future<String?> readSecret(String name) => _channel.invokeMethod('readSecret', name);
  @override
  Future<void> writeSecret(String name, String? value) =>
      _channel.invokeMethod('writeSecret', {'name': name, 'value': value});
  @override
  Future<void> keepAlive({required bool isNeeded}) => _channel.invokeMethod('keepAlive', isNeeded);
  @override
  Future<void> openPage(Uri page) => _channel.invokeMethod('openPage', '$page');
  @override
  Future<void> install(String path) => _channel.invokeMethod('install', path);
  @override
  Future<List<({int at, String reason})>> exits({required int after}) async => [
    for (final exit in await _channel.invokeListMethod<Object?>('exits', after) ?? const [])
      if (exit case {'at': final int at, 'reason': final String reason}) (at: at, reason: reason),
  ];
  @override
  Future<List<String>> farewells() async =>
      Platform.isAndroid ? await _channel.invokeListMethod<String>('farewells') ?? const [] : const [];
  @override
  Future<void> shareFiles(List<String> paths) => _channel.invokeMethod('shareFiles', paths);
  @override
  Future<void> share(String text) => _channel.invokeMethod('share', text);
  @override
  Future<bool> save(String text, {required String name, required String type}) async =>
      await _channel.invokeMethod<bool>('save', {'text': text, 'name': name, 'type': type}) ?? false;
  @override
  Future<String> sha256(String text) async => (await _channel.invokeMethod<String>('sha256', text))!;
  @override
  Future<void> allowFloating(double? aspect) => _channel.invokeMethod('allowFloating', aspect);
  @override
  Future<bool> float() async => await _channel.invokeMethod<bool>('float') ?? false;
  @override
  late final Stream<bool> floating = _floating.receiveBroadcastStream().map((isFloating) => isFloating == true);
  @override
  Stream<VoiceNews> voice() => _voice.receiveBroadcastStream().map((news) {
    final map = news as Map, state = map['state'];
    return (text: map['text'] as String?, state: VoiceState.values.where((one) => one.name == state).firstOrNull);
  });
  @override
  late final Stream<String> links = _links.receiveBroadcastStream().map((text) => text as String);
}
