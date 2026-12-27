import 'package:flutter/services.dart';

typedef Address = ({String host, int port});

/// Голос в домашней сети: объявляет наш порт и называет адреса таких же приложений рядом.
abstract interface class Beacon {
  /// Объявляет и ищет, пока на поток подписаны. Себя тоже может назвать.
  Stream<Address> shine(int port);
}

/// Bonjour на iPhone, NSD на Android: одно и то же объявление понимают оба.
class SystemBeacon implements Beacon {
  const SystemBeacon();

  static const _channel = EventChannel('axrtube/beacon');

  @override
  Stream<Address> shine(int port) => _channel
      .receiveBroadcastStream(port)
      .where((news) => news is Map && news['host'] is String && news['port'] is int)
      .map((news) => (host: (news as Map)['host'] as String, port: news['port'] as int));
}
