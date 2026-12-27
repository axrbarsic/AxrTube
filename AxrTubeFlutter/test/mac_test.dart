import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:axrtube/cinema/cinema.dart';
import 'package:axrtube/core/json.dart';
import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/mac/film_bytes.dart';
import 'package:axrtube/mac/film_lines.dart';
import 'package:axrtube/mac/torrent.dart';
import 'package:axrtube/mac/tv_finder.dart';
import 'package:axrtube/neighbours/beacon.dart';
import 'package:axrtube/neighbours/lender.dart';
import 'package:axrtube/neighbours/neighbour.dart';
import 'package:axrtube/downloads/silence.dart';
import 'package:axrtube/neighbours/seal.dart';
import 'package:axrtube/tv/tv_host.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'cinema_test.dart' show PaperLink;
import 'fakes.dart';
import 'neighbours_test.dart' show hash, until;
import 'tv_test.dart' show Room;

/// Телевизор без Android: принимает линии и спрашивает по ним.
class PaperDoor {
  late final ServerSocket _door;
  final lines = <Socket>[];

  Future<int> open() async {
    _door = await ServerSocket.bind(InternetAddress.anyIPv6, 0);
    _door.listen(lines.add);
    return _door.port;
  }

  /// Просит [count] байт с [place] и бросает линию, как плеер при перемотке.
  Future<(int, List<int>)> ask(String key, int place, int count) async {
    final line = lines.removeAt(0), heard = BytesBuilder(), isEnough = Completer<void>();
    final hello = 'AXR1 $key 0\n'.length;
    line.listen(
      (bytes) {
        heard.add(bytes);
        if (heard.length >= hello + 8 + count && !isEnough.isCompleted) isEnough.complete();
      },
      onDone: () => isEnough.isCompleted ? null : isEnough.complete(),
      onError: (_) {},
    );
    line.write('AXR1 $key $place\n');
    await isEnough.future.timeout(const Duration(seconds: 5));
    line.destroy();
    final all = heard.toBytes();
    expect(ascii.decode(all.sublist(0, hello)), 'AXR1 $key 0\n');
    return (
      ByteData.sublistView(all, hello, hello + 8).getInt64(0),
      all.sublist(hello + 8, all.length < hello + 8 + count ? all.length : hello + 8 + count),
    );
  }
}

class OneVoice implements Beacon {
  const OneVoice(this.addresses);
  final List<Address> addresses;
  @override
  Stream<Address> shine(int port) => Stream.fromIterable(addresses);
}

/// Кусок торрента, который никак не приходит.
class StuckFilm implements FilmBytes {
  @override
  Future<int> length() async => 1000;
  @override
  Stream<List<int>> from(int place) => StreamController<List<int>>().stream;
}

void main() {
  test('телевизор читает файл по линии компьютера с любого места, линии возобновляются', () async {
    final folder = temporaryFolder(), bytes = List.generate(300000, (index) => (index * 7 + index ~/ 256) & 255);
    final file = File('${folder.path}/film.mkv')..writeAsBytesSync(bytes);
    final door = PaperDoor(), port = await door.open();
    final lines = FilmLines('127.0.0.1', port, 'k1', DiskFilm(file))..start();
    final key = 'k1';
    for (final place in [0, 123456, 299990, 5, 200000, 77]) {
      await until(() => door.lines.isNotEmpty);
      final want = (bytes.length - place).clamp(0, 5000);
      final (size, part) = await door.ask(key, place, want);
      expect((size, part.length), (bytes.length, want));
      expect(part, bytes.sublist(place, place + want));
    }
    lines.close();
  });

  test('занятые впустую линии сменяются новыми', () async {
    final door = PaperDoor(), port = await door.open(), lines = FilmLines('127.0.0.1', port, 'k', StuckFilm())..start();
    await until(() => door.lines.length == 4);
    for (var turn = 0; turn < 4; turn++) {
      final (size, _) = await door.ask('k', 0, 0);
      expect(size, 1000);
    }
    await until(() => door.lines.length == 4);
    lines.close();
  });

  test('компьютер находит свой телевизор среди чужих адресов, просьбы доходят', () async {
    final asked = <Object?>[];
    Lender lender(String key, String system) => Lender(
      Seal(key, hash),
      about: () => Greeting(
        id: system,
        system: system,
        port: 1,
        silence: const Silence(),
        sounds: const {},
        films: const {},
        wanted: const {},
      ).toMap(),
      soundOf: (_) => null,
      onVisit: (_, {required hasNews}) => fail('у компьютера порта нет'),
      onOrder: (order) async {
        asked.add(order);
        return {'хорошо': true};
      },
    );
    final tv = lender('общий', 'TV'), phone = lender('общий', 'Android'), alien = lender('чужой', 'TV');
    final ports = [await alien.open(), await phone.open(), await tv.open()];
    final finder = TvFinder(
      OneVoice([for (final port in ports) (host: '::1', port: port)]),
      http.Client(),
      hash,
      () => 'общий',
    )..start();
    await until(() => finder.address != null);
    expect(finder.address!.port, ports.last);
    expect(await finder.tell({'do': 'look'}), {'хорошо': true});
    expect(asked, [
      {'do': 'look'},
    ]);
    await tv.close();
    await finder.refresh();
    expect(finder.address, isNull);
    finder.dispose();
    await phone.close();
    await alien.close();
  });

  test('дверь: телевизор говорит, куда звонить, и читает фильм через неё', () async {
    Cinema cinema() =>
        Cinema(PaperLink(), SavedMap(File('${temporaryFolder().path}/cinema.json')), hash: hash, keyOf: () => 'общий');
    final tv = Room(isTv: true), films = cinema(), host = TvHost(tv.services.playback, cinema: films);
    final answer = await host.obey({'do': 'door', 'claims': true, 'hand': 'mac'}) as Map;
    expect('$answer', isNot(contains('дверь')));
    expect(answer['whose'], 'mine');
    expect(await films.accept('film-1', {'door': 'дверь'}), isFalse, reason: 'открытым текстом не верим');
  });

  test('в раздаче остаются только фильмы, серии по порядку, пробник в стороне', () {
    final torrent = Torrent.read(
      1,
      const Json({
        'name': 'Сериал',
        'files': [
          {'name': 'S01E02.mkv', 'length': 900},
          {'name': 'sample.mkv', 'length': 20},
          {'name': 'S01E01.mkv', 'length': 1000},
          {'name': 'info.nfo', 'length': 5000},
        ],
      }),
      null,
    )..done = [450, 0, 1000, 0];
    expect([for (final film in torrent.films) film.name], ['S01E01.mkv', 'S01E02.mkv']);
    expect([for (final film in torrent.films) torrent.partOf(film)], [1.0, 0.5]);
  });
}
