import 'dart:convert';
import 'dart:io';

import 'package:axrtube/cinema/cinema.dart';
import 'package:axrtube/cinema/cinema_file.dart';
import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/look/toast.dart';
import 'package:axrtube/torrents/film_shop.dart';
import 'package:axrtube/torrents/phone_torrents.dart';
import 'package:axrtube/torrents/torrent.dart';
import 'package:axrtube/torrents/torrents.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cinema_test.dart' show PaperLink;
import 'fakes.dart';
import 'neighbours_test.dart' show hash;

const id = '08ada5a7a6183aae1e09d831df6748d566095a10';

/// Движок на бумаге: помнит, о чём просили.
class PaperTorrents extends Torrents {
  final asked = <String>[];
  List<int> added = const [];
  @override
  bool canStream = false;
  final torrent = Torrent(id, 'Сериал', const [
    (index: 0, name: 'poster.jpg', folder: '', size: 10),
    (index: 1, name: 'S01E01.mkv', folder: '', size: 3 << 30),
    (index: 2, name: 'S01E02.mkv', folder: '', size: 3 << 30),
  ]);

  @override
  List<Torrent> get all => [torrent];
  @override
  Future<void> start() async {}
  @override
  Future<Torrent> add(List<int> what) async {
    added = what;
    return torrent;
  }

  @override
  Future<void> choose(Torrent torrent, Set<int> files) async => asked.add('choose $files');
  @override
  Future<void> resume(Torrent torrent) async => asked.add('resume');
  @override
  Future<void> pause(Torrent torrent) async => asked.add('pause');
  @override
  Future<void> remove(Torrent torrent, {required bool withFiles}) async => asked.add('remove');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PaperTorrents torrents;
  late Cinema cinema;
  late FakeDevice device;
  late Toasts toasts;
  late List<Video> shown;
  late FilmShop shop;

  setUp(() {
    final folder = temporaryFolder();
    (torrents, device, toasts, shown) = (PaperTorrents(), FakeDevice(folder), Toasts(), []);
    cinema = Cinema(PaperLink(), SavedMap(File('${folder.path}/cinema.json')), hash: hash, keyOf: () => 'ключ');
    shop = FilmShop(device, cinema, torrents, toasts, show: (film, following) async => shown = [film, ...following]);
  });
  tearDown(() => toasts.dispose());

  test('ссылка magnet сразу открывает первую серию и качает только её', () async {
    device.free = 100 << 30;
    await shop.take(' magnet:?xt=urn:btih:$id ');
    expect(torrents.asked, ['choose {1}', 'resume']);
    expect(shown, hasLength(2), reason: 'за первой серией пойдёт вторая');
    expect(isCinema(shown.first.id), isTrue);
    expect('${cinema.source(shown.first.id).url}', 'torrent:$id/1');
    expect(shop.work, isNull);
  });

  test('пробный сериал лежит в приложении и открывается без ссылки', () async {
    device.free = 100 << 30;
    await shop.takeSample();
    expect(
      utf8.decode(torrents.added, allowMalformed: true),
      allOf(startsWith('d8:announce'), contains('Pioneer.One')),
    );
    expect(shown, isNotEmpty);
  });

  test('начатая серия докачивается вместе с новой', () async {
    device.free = 100 << 30;
    torrents.torrent
      ..done = [0, 1 << 30, 0]
      ..wanted = {1};
    await shop.play(torrents.torrent, torrents.torrent.films.last);
    expect(torrents.asked.first, 'choose {2, 1}');
  });

  test('без места фильм не открывается и ничего не качает', () async {
    device.free = 1 << 30;
    await shop.take('magnet:?xt=urn:btih:$id');
    expect(torrents.asked, isEmpty);
    expect(shown, isEmpty);
    expect(toasts.value, contains('Не хватает места'));
  });

  test('потоком серия смотрится и почти без места, ничего не скачивая', () async {
    torrents.canStream = true;
    device.free = 1 << 30;
    await shop.play(torrents.torrent, torrents.torrent.films.first);
    expect(torrents.asked, ['resume']);
    expect(shown, hasLength(2));
    expect(cinema.isStream(shown.first.id), isTrue);
    expect(torrents.torrent.wanted, isEmpty);
  });

  test('велели скачать, а места нет: серию всё равно можно смотреть', () async {
    torrents
      ..canStream = true
      ..torrent.wanted = {1, 2};
    device.free = 1 << 30;
    await shop.play(torrents.torrent, torrents.torrent.films.first);
    expect(torrents.asked, ['choose {2}', 'resume']);
    expect(shown, isNotEmpty);
  });

  test('на совсем полном телефоне и поток не начнётся', () async {
    torrents.canStream = true;
    device.free = 100 << 20;
    await shop.play(torrents.torrent, torrents.torrent.films.first);
    expect(torrents.asked, isEmpty);
    expect(toasts.value, contains('Телефон заполнен'));
  });

  test('чужой файл не открывается', () async {
    await shop.take('/tmp/letter.pdf');
    expect(shown, isEmpty);
    expect(toasts.value, contains('Нужен фильм'));
  });

  test('Android рассказывает о раздачах, ошибка доходит словами', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('axrtube/torrents');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'add') throw PlatformException(code: 'torrent', message: 'Торренты качаются только по Wi-Fi');
      return {
        'info_hash': id,
        'name': 'Sintel',
        'order': 0,
        'files': [
          {'name': 'Sintel.mp4', 'length': 100},
        ],
        'done': [40],
        'live': true,
        'speed': 1.5,
        'peers': 7,
        'problem': null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final phone = PhoneTorrents(), sintel = await phone.add([1]);
    expect((sintel.id, sintel.isLive, sintel.speed, sintel.peers), (id, true, 1.5, 7));
    expect(sintel.partOf(sintel.films.single), 0.4);
    expect(() => phone.resume(sintel), throwsA(predicate((Object error) => '$error'.contains('только по Wi-Fi'))));
  });
}
