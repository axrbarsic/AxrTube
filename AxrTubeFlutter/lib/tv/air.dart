import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Новость по воздуху: кто-то рядом появился, пропал или прислал кусок сообщения.
typedef AirNews = ({String peer, bool? isNear, Uint8List? data});

/// Bluetooth между телефоном и телевизором. Роутер в нём не участвует: бывают сети, где он не пускает
/// домашние устройства друг к другу.
abstract interface class Air {
  /// Телевизор объявляет себя, телефон его ищет, пока на поток подписаны.
  Stream<AirNews> open({required bool isTv});

  /// Куски приходят по порядку, но режет их система, как ей удобно.
  Future<void> send(String peer, Uint8List data);

  /// Телевизор: приложение закроют, а телефону с этим ключом система всё равно ответит и по просьбе откроет AxrTube.
  Future<void> guard(String? key);
}

class SystemAir implements Air {
  const SystemAir();

  static const _news = EventChannel('axrtube/air'), _orders = MethodChannel('axrtube/air/send');

  @override
  Stream<AirNews> open({required bool isTv}) => _news
      .receiveBroadcastStream(isTv)
      .where((news) => news is Map && news['peer'] is String)
      .map(
        (news) =>
            (peer: (news as Map)['peer'] as String, isNear: news['isNear'] as bool?, data: news['data'] as Uint8List?),
      );

  @override
  Future<void> send(String peer, Uint8List data) => _orders.invokeMethod('send', {'peer': peer, 'data': data});

  @override
  Future<void> guard(String? key) => _orders.invokeMethod('guard', key);
}

/// Сообщение для узкого канала: сжатое, с длиной впереди.
abstract final class Parcel {
  /// Прислать может кто угодно рядом, поэтому велики не бывают ни посылка, ни то, что из неё развернётся.
  static const longest = 64 << 10, _unpacked = 512 << 10, head = 4;

  static Uint8List wrap(String text) {
    final body = gzip.encode(utf8.encode(text));
    if (body.length > longest) throw const FormatException('Сообщение слишком длинное');
    final all = Uint8List(head + body.length)..setAll(head, body);
    ByteData.sublistView(all).setUint32(0, body.length);
    return all;
  }

  static String unwrap(Uint8List body) {
    final out = _Measured(_unpacked), door = gzip.decoder.startChunkedConversion(out);
    for (var at = 0; at < body.length; at += 512) {
      door.add(Uint8List.sublistView(body, at, (at + 512).clamp(0, body.length)));
    }
    door.close();
    return utf8.decode(out.bytes.takeBytes());
  }
}

class _Measured implements Sink<List<int>> {
  _Measured(this._limit);

  final int _limit;
  final bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> data) {
    if (bytes.length + data.length > _limit) throw const FormatException('Сообщение слишком длинное');
    bytes.add(data);
  }

  @override
  void close() {}
}

/// Собирает сообщения одного собеседника из кусков.
class ParcelDesk {
  final _bytes = BytesBuilder();

  /// Готовые сообщения. [FormatException] — собеседник говорит не по-нашему, и продолжать с ним нечего.
  List<String> take(Uint8List piece) {
    _bytes.add(piece);
    final ready = <String>[];
    while (_bytes.length >= Parcel.head) {
      final all = _bytes.toBytes(), size = ByteData.sublistView(all).getUint32(0), end = Parcel.head + size;
      if (size > Parcel.longest) throw const FormatException('Сообщение слишком длинное');
      if (all.length < end) break;
      ready.add(Parcel.unwrap(Uint8List.sublistView(all, Parcel.head, end)));
      _bytes
        ..clear()
        ..add(Uint8List.sublistView(all, end));
    }
    return ready;
  }
}
