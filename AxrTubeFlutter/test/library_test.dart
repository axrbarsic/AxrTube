import 'dart:io';
import 'dart:typed_data';

import 'package:axrtube/downloads/sound_library.dart';
import 'package:axrtube/youtube/player_info.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

/// Сервер со звуком: отдаёт куски по `Range` и умеет обрываться.
class SoundServer {
  SoundServer(int size) : body = Uint8List.fromList(List.generate(size, (index) => index % 251));

  final Uint8List body;
  final ranges = <String>[];

  /// Номера запросов, на которых связь рвётся.
  Set<int> failures = {};

  late final client = MockClient((request) async {
    if (request.url.host == 'captions.test') return http.Response('WEBVTT\n\n00:01.000 --> 00:02.000\nHi', 200);
    ranges.add(request.headers['Range']!);
    if (failures.contains(ranges.length)) throw const SocketException('обрыв');
    final [from, to] = request.headers['Range']!.replaceFirst('bytes=', '').split('-').map(int.parse).toList();
    if (from >= body.length) return http.Response('', 416);
    final part = body.sublist(from, (to + 1).clamp(0, body.length));
    return http.Response.bytes(part, 206, headers: {'content-range': 'bytes $from-$to/${body.length}'});
  });
}

Future<void> settle(SoundLibrary library) async {
  for (var turn = 0; turn < 400 && library.waiting.isNotEmpty; turn++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  await Future<void>.delayed(const Duration(milliseconds: 5));
}

void main() {
  const size = SoundLibrary.chunk * 2 + 500;
  late Directory folder;
  late FakeDevice device;
  setUp(() => (folder, device) = (temporaryFolder(), FakeDevice()));
  tearDown(() => folder.deleteSync(recursive: true));

  SoundLibrary library(SoundServer server, {FindSound? find}) =>
      SoundLibrary(folder, device, server.client, find ?? (id) async => sourceOf(id, size: size), pause: (_) async {});

  test('обрыв не теряет начатого, файл целый, после перезапуска он на месте', () async {
    final server = SoundServer(size)..failures = {2};
    final track = CaptionTrack(
      url: Uri.parse('https://captions.test/1'),
      language: 'ru',
      name: '',
      isRecognized: false,
    );
    final first = library(
      server,
      find: (id) async => sourceOf(id, size: size, captions: [track]),
    );
    first.download(video('a'));
    await settle(first);
    expect(server.ranges.map((range) => range.split('=').last.split('-').first), [
      '0',
      '1048576',
      '1048576',
      '2097152',
    ]);
    expect(device.awake, [true, false]);

    final sound = library(server)['a']!;
    expect(sound.file.readAsBytesSync(), server.body);
    expect((sound.video.title, sound.size, sound.readCues().single.text), ('Ролик a', size, 'Hi'));
    expect(folder.listSync().where((file) => file.path.endsWith('.part')), isEmpty);
  });

  test('другая дорожка не приклеивается к начатой', () async {
    final server = SoundServer(size)..failures = {2};
    var asked = 0;
    final sounds = library(
      server,
      find: (id) async => sourceOf(id, size: size, itag: asked++ == 0 ? 140 : 251),
    );
    sounds.download(video('a'));
    await settle(sounds);
    expect(server.ranges[2], startsWith('bytes=0-'));
    expect(sounds['a']!.file.readAsBytesSync(), server.body);
  });

  test('нет места: человек видит причину, телефон не забит', () async {
    device.free = SoundLibrary.reserve;
    final server = SoundServer(size), sounds = library(server);
    sounds.download(video('a'));
    await settle(sounds);
    expect(sounds.problems['a'], contains('Мало места'));
    expect((server.ranges.isEmpty, sounds['a']), (true, null));
  });

  test('отмена и удаление не оставляют файлов', () async {
    final server = SoundServer(size), sounds = library(server);
    sounds.addListener(() {
      if ((sounds.progress('a') ?? 0) > 0.3 && sounds['a'] == null) sounds.cancel('a');
    });
    sounds.download(video('a'));
    await settle(sounds);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(sounds['a'], isNull);
    sounds.download(video('b'));
    await settle(sounds);
    sounds.remove('b');
    expect(folder.listSync().map((file) => file.uri.pathSegments.last), ['queue.plan']);
  });

  test('очередь переживает закрытие приложения', () async {
    final server = SoundServer(size);
    // Первая закачка не заканчивается никогда: приложение закрыли посреди неё.
    library(server, find: (_) => Future.any([]))
      ..download(video('a'))
      ..download(video('b'));
    final next = library(server)..resume();
    await settle(next);
    expect(next.saved.map((sound) => sound.video.id).toSet(), {'a', 'b'});
  });
}
