import 'dart:async';
import 'dart:io';

import 'package:axrtube/account/profile.dart';
import 'package:axrtube/core/json.dart';
import 'package:axrtube/downloads/live_part.dart';
import 'package:axrtube/downloads/helpers.dart';
import 'package:axrtube/downloads/pace.dart';
import 'package:axrtube/downloads/saved_sound.dart';
import 'package:axrtube/downloads/silence.dart';
import 'package:axrtube/downloads/sound_download.dart';
import 'package:axrtube/downloads/sound_library.dart';
import 'package:axrtube/neighbours/beacon.dart';
import 'package:axrtube/neighbours/neighbourhood.dart';
import 'package:axrtube/neighbours/seal.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'fakes.dart';
import 'library_test.dart' show SoundServer;

/// Вместо Bonjour: все объявленные порты этого компьютера.
class Street implements Beacon {
  final _ports = <int>[];
  final _voices = StreamController<int>.broadcast();

  @override
  Stream<Address> shine(int port) async* {
    _ports.add(port);
    _voices.add(port);
    for (final known in [..._ports]) {
      yield (host: '127.0.0.1', port: known);
    }
    yield* _voices.stream.map((other) => (host: '127.0.0.1', port: other));
  }
}

/// Не настоящая сумма, но от каждой буквы зависит.
Future<String> hash(String text) async =>
    text.codeUnits.fold(7, (sum, unit) => (sum * 1000003 + unit) & 0x7fffffffffff).toRadixString(16);

class Phone {
  Phone(Street street, {String? key = 'общий', this.refuses = false}) {
    library = SoundLibrary(folder, device, server.client, (id) async {
      asked.add(id);
      if (refuses) throw const Suspected();
      return sourceOf(id, size: size);
    }, pause: (_) async {});
    near = Neighbourhood(
      library: library,
      beacon: street,
      client: http.Client(),
      folder: folder,
      freeSpace: device.freeSpace,
      hash: hash,
      keyOf: () => key,
      isAllowed: () async => true,
      isOnScreen: () => true,
      system: 'iPhone',
    );
  }

  static const size = 5000;
  final folder = temporaryFolder(), device = FakeDevice(), server = SoundServer(size), asked = <String>[];
  bool refuses;
  late final SoundLibrary library;
  late final Neighbourhood near;

  Future<void> leave() async {
    await near.dispose();
    library.dispose();
    folder.deleteSync(recursive: true);
  }
}

Future<void> until(bool Function() isDone) async {
  for (var turn = 0; turn < 400 && !isDone(); turn++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(isDone(), isTrue, reason: 'не дождались');
}

class Pair implements Helpers {
  Pair({this.silences = const [], this.sharers = 2});

  @override
  List<Silence> silences;
  @override
  int sharers;
  @override
  String? get names => 'Android';
  @override
  bool has(String videoId, {required bool withFilm}) => false;
  @override
  bool takes(String videoId) => false;
  @override
  Future<SavedSound?> borrow(DownloadOrder order) async => null;
}

void main() {
  final usual = DownloadTicks.step;
  setUpAll(() => DownloadTicks.step = Duration.zero);
  tearDownAll(() => DownloadTicks.step = usual);
  final phones = <Phone>[];
  tearDown(() async {
    for (final phone in phones) {
      await phone.leave();
    }
    phones.clear();
  });

  Future<(Phone, Phone)> pair({String? other = 'общий', bool refuses = false}) async {
    final street = Street(), first = Phone(street), second = Phone(street, key: other, refuses: refuses);
    phones.addAll([first, second]);
    await first.near.refresh();
    await second.near.refresh();
    return (first, second);
  }

  test('готовый ролик берётся у соседа целиком, YouTube не спрашивают даже после отказа', () async {
    final (first, second) = await pair(refuses: true);
    first.library.download(video('a'));
    await until(() => first.library['a'] != null);
    File('${first.folder.path}/a.vtt').writeAsStringSync('WEBVTT\n\n00:01.000 --> 00:02.000\nHi');
    second.library.download(video('b'));
    await until(() => second.library.quietUntil != null && !second.library.isMoving);
    expect(second.asked, ['b']);

    await until(() => second.near.names != null);
    second.library.download(video('c'));
    second.library.download(video('a'), isFresh: true);
    await second.near.dispose();
    await second.near.refresh();
    await until(() => second.library['a'] != null);
    final sound = second.library['a']!;
    expect(sound.file.readAsBytesSync(), first.server.body);
    expect((sound.video.title, sound.isFresh), ('Ролик a', true));
    expect(second.asked, isNot(contains('a')));
    expect(second.folder.listSync().where((file) => file.path.endsWith('.part')), isEmpty);
  });

  test('отказ одному слышат оба, ответ YouTube снимает запрет у обоих', () async {
    final (first, second) = await pair(refuses: true);
    await until(() => first.near.names != null && second.near.names != null);
    second.library.download(video('b'));
    await until(() => first.library.quietUntil != null);
    first.library.download(video('n'), isFresh: true);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(first.asked, isEmpty, reason: 'новинка ждёт конца чужой паузы');

    second.refuses = false;
    second.library.retry(isAsked: true);
    await until(() => first.library.quietUntil == null);
    expect(second.library.quietUntil, isNull);
  });

  test('чужому аккаунту не отвечают и сами его не слушают', () async {
    final (first, second) = await pair(other: 'чужой');
    first.library.download(video('a'));
    await until(() => first.library['a'] != null);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect((first.near.names, second.near.names), (null, null));
    second.library.download(video('a'));
    await until(() => second.library['a'] != null);
    expect(second.asked, ['a']);
  });

  test('гость ни с кем не говорит', () async {
    final (first, second) = await pair(other: null);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((first.near.names, second.near.names), (null, null));
  });

  test('новинку, нужную обоим, качает ровно один', () async {
    final (first, second) = await pair(refuses: true);
    // Оба молчат, очереди стоят и видны друг другу.
    second.library.download(video('x'));
    await until(() => second.library.quietUntil != null && first.library.quietUntil != null);
    final ids = [for (var number = 0; number < 12; number++) 'fresh$number'];
    for (final phone in [first, second]) {
      for (final id in ids) {
        phone.library.download(video(id), isFresh: true);
      }
    }
    await first.near.dispose();
    await second.near.dispose();
    await first.near.refresh();
    await second.near.refresh();
    await until(() => first.near.names != null && second.near.names != null);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    for (final id in ids) {
      expect(first.near.takes(id), isNot(second.near.takes(id)), reason: id);
    }
    expect((first.near.sharers, second.near.sharers), (2, 2));

    await second.near.dispose();
    expect(second.library.quietUntil, isNotNull);
    expect(first.library.quietUntil, isNotNull, reason: 'сосед ушёл, а запрет остался');
  });

  test('сосед не отдал файл: в тишину YouTube всё равно не спрашивают', () async {
    final (first, second) = await pair(refuses: true);
    first.library.download(video('a'));
    await until(() => first.library['a'] != null);
    second.library.download(video('b'));
    await until(() => second.library.quietUntil != null && !second.library.isMoving);
    first.library['a']!.file.deleteSync();
    await second.near.dispose();
    await second.near.refresh();
    await until(() => second.near.names != null);
    second.library.download(video('a'), isFresh: true);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect((second.library['a'], second.library.progress('a')), (null, 0));
    expect(second.asked.where((id) => id == 'a').length, lessThanOrEqualTo(1));
    expect(second.library.problems['a'], isNot(contains('Сосед')));
  });

  test('подпись: другой ключ, другой текст и старое письмо не проходят', () async {
    var now = DateTime(2026);
    final seal = Seal('ключ', hash, now: () => now), other = Seal('чужой', hash, now: () => now);
    final signed = await seal.of('GET /hello/1', '');
    Future<bool> check(Seal seal, String what) =>
        seal.isOurs(what, '', at: signed[Seal.time], signed: signed[Seal.sign]);
    expect(await check(seal, 'GET /hello/1'), isTrue);
    expect(await check(seal, 'GET /hello/2'), isFalse);
    expect(await check(other, 'GET /hello/1'), isFalse);
    expect(await seal.isOurs('GET /hello/1', '', at: null, signed: null), isFalse);
    now = now.add(const Duration(minutes: 6));
    expect(await check(seal, 'GET /hello/1'), isFalse);
  });

  test('с соседом каждый спрашивает вдвое реже, а чужой запрет кончается вместе с чужим ответом', () {
    var now = DateTime(2026);
    Duration spentOn(DownloadPace pace, int count) {
      now = DateTime(2026);
      for (var turn = 0; turn < count; turn++) {
        now = now.add(pace.turn());
      }
      return now.difference(DateTime(2026));
    }

    final alone = spentOn(DownloadPace(now: () => now), 60);
    final paired = spentOn(DownloadPace(now: () => now)..helpers = Pair(), 60);
    expect(paired.inSeconds / alone.inSeconds, closeTo(2, 0.4));

    now = DateTime(2026);
    final refused = Silence(refusedAt: now, until: now.add(const Duration(minutes: 10)));
    final helpers = Pair(silences: [refused]), pace = DownloadPace(now: () => now)..helpers = helpers;
    expect(pace.quiet, const Duration(minutes: 10));
    expect(pace.limit(isFresh: true, isFree: true), 0);
    helpers.silences = [refused, Silence(okAt: now.add(const Duration(seconds: 1)))];
    expect(pace.quiet, isNull);
  });

  test('ключ у телефонов общий, хотя картинку YouTube отдаёт разного размера', () {
    String? key(String picture, {String? id}) => Profile.read(
      Json({
        'accountItem': {
          'accountName': {'simpleText': 'Имя'},
          'accountPhoto': {
            'thumbnails': [
              {'url': picture},
            ],
          },
          'serviceEndpoint': {'obfuscatedGaiaId': ?id},
        },
      }),
    )?.$3;
    expect(key('https://a.test/abc=s48'), key('https://b.test/abc=s108-c'));
    expect(key('https://a.test/abc=s48', id: '42'), '42');
  });
}
