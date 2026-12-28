import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:axrtube/tv/air.dart';
import 'package:axrtube/tv/tv_air.dart';
import 'package:flutter_test/flutter_test.dart';

import 'neighbours_test.dart' show hash, until;

/// Воздух в одной комнате: телефон и телевизор слышат друг друга, сообщения приходят мелкими кусками.
class Room {
  final phone = _Side('телефон'), tv = _Side('телевизор');

  Room() {
    phone.other = tv;
    tv.other = phone;
  }

  void meet({bool isNear = true}) {
    phone.say((peer: tv.name, isNear: isNear, data: null));
    tv.say((peer: phone.name, isNear: isNear, data: null));
  }
}

class _Side implements Air {
  _Side(this.name);

  final String name;
  late final _Side other;
  final _news = StreamController<AirNews>.broadcast();
  final sent = <Uint8List>[];
  int opened = 0;
  bool isDeaf = false;
  final guards = <String?>[];

  @override
  Future<void> guard(String? key) async => guards.add(key);

  void say(AirNews news) => _news.add(news);

  @override
  Stream<AirNews> open({required bool isTv}) {
    opened++;
    return _news.stream;
  }

  @override
  Future<void> send(String peer, Uint8List data) async {
    sent.add(data);
    if (other.isDeaf) return;
    for (var at = 0; at < data.length; at += 20) {
      other.say((peer: name, isNear: null, data: Uint8List.sublistView(data, at, min(at + 20, data.length))));
    }
  }
}

void main() {
  late Room room;
  late List<Object?> heard;
  setUp(() => (room, heard) = (Room(), []));

  TvAir phone({String? key = 'общий', bool Function()? isAllowed}) => TvAir(
    room.phone,
    hash: hash,
    keyOf: () => key,
    isAllowed: isAllowed ?? () => true,
    patience: const Duration(milliseconds: 200),
    again: const Duration(milliseconds: 40),
  )..refresh();

  TvAir tv({String key = 'общий'}) => TvAir(
    room.tv,
    hash: hash,
    keyOf: () => key,
    isAllowed: () => true,
    onOrder: (order) async {
      heard.add(order);
      return {'echo': order};
    },
  )..refresh();

  test('телефон находит телевизор и получает ответ на каждую просьбу', () async {
    tv();
    final hand = phone();
    expect(await hand.tell({'do': 'pause'}), isNull, reason: 'рядом ещё никого');
    room.meet();
    await until(() => hand.hasTv.value);
    final long = {
      'do': 'open',
      'next': [for (var i = 0; i < 50; i++) 'Ролик $i'],
    };
    final answers = await Future.wait([
      hand.tell(long),
      hand.tell({'do': 'pause'}),
    ]);
    expect(answers, [
      {'echo': long},
      {
        'echo': {'do': 'pause'},
      },
    ]);
  });

  test('телевизор с другим аккаунтом своим не считается и просьб не слушает', () async {
    tv(key: 'чужой');
    final hand = phone();
    room.meet();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(hand.hasTv.value, isFalse);
    expect(heard, isEmpty);
    hand.close();
  });

  test('повторённое чужим сообщение с другим номером не проходит', () async {
    tv();
    final hand = phone();
    room.meet();
    await until(() => hand.hasTv.value);
    await hand.tell({'do': 'pause'});
    heard.clear();
    final map = jsonDecode(Parcel.unwrap(Uint8List.sublistView(room.phone.sent.last, Parcel.head))) as Map;
    await room.phone.send('', Parcel.wrap(jsonEncode({...map, 'number': 99})));
    await room.phone.send('', Parcel.wrap(jsonEncode({...map, 'body': '{"do":"stop"}'})));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(heard, isEmpty);
  });

  test('связь пропала: просьба не висит, значок уходит, а потом возвращается', () async {
    tv();
    final hand = phone();
    room.meet();
    await until(() => hand.hasTv.value);
    room.tv.isDeaf = true;
    final answer = hand.tell({'do': 'pause'});
    await Future<void>.delayed(Duration.zero);
    room.meet(isNear: false);
    expect(await answer, isNull);
    expect(hand.hasTv.value, isFalse);
    room.tv.isDeaf = false;
    // Нажали раньше, чем связь вернулась: просьба её дождётся.
    final late = hand.tell({'do': 'play'});
    room.meet();
    expect(await late, {
      'echo': {'do': 'play'},
    });
  });

  test('ключ для сторожа отдаёт только телевизор, а при выходе из аккаунта забирает', () {
    String? key = 'общий';
    phone();
    final set = TvAir(room.tv, hash: hash, keyOf: () => key, isAllowed: () => true, onOrder: (order) async => null)
      ..refresh();
    key = null;
    set
      ..refresh()
      ..refresh();
    expect(room.tv.guards, ['общий', null]);
    expect(room.phone.guards, isEmpty);
  });

  test('без аккаунта и вне экрана Bluetooth не трогаем', () async {
    phone(key: null);
    expect(room.phone.opened, 0);
    var isShown = true;
    final hand = phone(isAllowed: () => isShown);
    tv();
    room.meet();
    await until(() => hand.hasTv.value);
    isShown = false;
    hand.refresh();
    expect(hand.hasTv.value, isFalse);
    isShown = true;
    hand
      ..refresh()
      ..refresh();
    expect(room.phone.opened, 2);
  });

  test('слишком длинное, сжатая бомба и мусор отвергаются', () {
    final desk = ParcelDesk();
    expect(() => desk.take(Uint8List.fromList([255, 255, 255, 255])), throwsFormatException);
    final bomb = Uint8List.fromList(gzip.encode(Uint8List(8 << 20)));
    expect(bomb.length, lessThan(Parcel.longest));
    expect(() => Parcel.unwrap(bomb), throwsFormatException);
    expect(() => Parcel.unwrap(Uint8List.fromList([1, 2, 3, 4])), throwsFormatException);
    final two = [...Parcel.wrap('раз'), ...Parcel.wrap('два')];
    expect(ParcelDesk().take(Uint8List.fromList(two)), ['раз', 'два']);
  });
}
