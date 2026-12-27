import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:axrtube/downloads/hls_text.dart';
import 'package:axrtube/downloads/media_samples.dart';
import 'package:axrtube/downloads/mp4_file.dart';
import 'package:axrtube/downloads/live_part.dart';
import 'package:axrtube/downloads/sound_library.dart';
import 'package:axrtube/downloads/track_pull.dart';
import 'package:axrtube/journal/app_watch.dart';
import 'package:axrtube/journal/journal.dart';
import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

const master = '''
#EXTM3U
#EXT-X-MEDIA:URI="https://s.test/itag/233/xtags/dub/a",TYPE=AUDIO,GROUP-ID="233",NAME="English - dubbed-auto"
#EXT-X-MEDIA:URI="https://s.test/itag/233/xtags/own/a",TYPE=AUDIO,GROUP-ID="233",NAME="Русский - original"
#EXT-X-MEDIA:URI="https://s.test/itag/234/xtags/own/a",TYPE=AUDIO,GROUP-ID="234",NAME="Русский - original"
#EXT-X-STREAM-INF:BANDWIDTH=300000,CODECS="avc1.4D4015,mp4a.40.5",RESOLUTION=426x240,AUDIO="233"
https://s.test/itag/229/v
#EXT-X-STREAM-INF:BANDWIDTH=1400000,CODECS="avc1.4D401F,mp4a.40.2",RESOLUTION=1280x720,AUDIO="234"
https://s.test/itag/232/v
#EXT-X-STREAM-INF:BANDWIDTH=4000000,CODECS="vp09.00.40.08,mp4a.40.2",RESOLUTION=1920x1080,AUDIO="234"
https://s.test/itag/614/v
''';

/// Кусок звука: метка ID3 и пакеты ADTS, 22 050 Гц, стерео.
Uint8List sound(int packets, int fill) => Uint8List.fromList([
  ...[0x49, 0x44, 0x33, 3, 0, 0, 0, 0, 0, 2, 9, 9],
  for (var index = 0; index < packets; index++) ...[
    ...[0xFF, 0xF1, 0x5C, 0x80, 17 >> 3, (17 & 7) << 5 | 0x1F, 0xFC],
    ...List.filled(10, fill),
  ],
]);

/// Кусок картинки: по кадру на пакет TS, первый из них опорный.
Uint8List film(int frames, int first) {
  List<int> time(int mark, int value) => [
    mark << 4 | value >> 29 & 14 | 1,
    ...[value >> 22 & 255, value >> 14 & 254 | 1, value >> 7 & 255, value << 1 & 254 | 1],
  ];
  return Uint8List.fromList([
    for (var index = 0; index < frames; index++)
      ...() {
        final decode = (first + index) * 3600;
        final body = [
          ...[0, 0, 1, 0xE0, 0, 0, 0x80, 0xC0, 10, ...time(3, decode + 7200), ...time(1, decode)],
          ...[0, 0, 0, 1, 9, 0xF0],
          if (index == 0) ...[0, 0, 0, 1, 0x67, 77, 64, 31, 5, 0, 0, 0, 1, 0x68, 6, 7],
          ...[0, 0, 1, index == 0 ? 0x65 : 0x41, 1, 2, 3],
        ];
        final spare = 184 - body.length;
        return [
          ...[0x47, 0x41, 0, 0x30, spare - 1, if (spare > 1) 0, ...List.filled(spare - 2, 255)],
          ...body,
        ];
      }(),
  ]);
}

int find(Uint8List bytes, String name) => latin1.decode(bytes).indexOf(name);

void main() {
  test('из голосов берётся русский, даже если это дубляж', () {
    String voice(String name, String language, String path) =>
        '#EXT-X-MEDIA:URI="https://s.test/$path",TYPE=AUDIO,GROUP-ID="1",LANGUAGE="$language",NAME="$name"';
    final base = Uri.parse('https://s.test/'), english = voice('English - original', 'en', 'en');
    HlsTrack? of(List<String> voices) => HlsMaster.read(voices.join('\n'), base).sound(lightest: false);
    expect(of([english, voice('Russian - dubbed-auto', 'ru', 'ru')])?.list.path, '/ru');
    expect(of([voice('German - dubbed-auto', 'de', 'de'), english])?.list.path, '/en');
  });

  late Directory folder;
  setUp(() => folder = temporaryFolder());
  tearDown(() => folder.deleteSync(recursive: true));

  test('из списка берётся оригинал, а картинка только в H.264', () {
    final all = HlsMaster.read(master, Uri.parse('https://s.test/m'));
    expect((all.sound(lightest: true)!.name, all.sound(lightest: true)!.codec), ('233own', 'mp4a.40.5'));
    expect(all.sound(lightest: false)!.name, '234own');
    expect(
      [
        for (final side in [1080, 720, 480, 100]) all.picture(side: side)!.name,
      ],
      ['232', '232', '229', '229'],
    );
  });

  test('звук: заголовки пакетов убраны, настройка декодера верная', () {
    final piece = AacPiece.read(sound(3, 7), isWide: true);
    expect((piece.samples.length, piece.rate, piece.bytes.length), (3, 22050, 30));
    expect(piece.setup, [0x2B, 0x92, 0x08, 0x00]);
    expect(AacPiece.read(sound(1, 7), isWide: false).setup, [0x13, 0x90]);
    expect(() => AacPiece.read(Uint8List.fromList(utf8.encode('<html>отказ')), isWide: false), throwsFormatException);
  });

  test('картинка: кадры с временем и опорным кадром, настройки вынесены в заголовок', () {
    final piece = FilmPiece.read(film(3, 10));
    expect(piece.samples, [
      (size: 8, decode: 36000, show: 43200, isKey: true),
      (size: 8, decode: 39600, show: 46800, isKey: false),
      (size: 8, decode: 43200, show: 50400, isKey: false),
    ]);
    expect(piece.bytes.sublist(0, 8), [0, 0, 0, 4, 0x65, 1, 2, 3]);
    expect(piece.setup.sublist(0, 4), [1, 77, 64, 31]);
  });

  test('сборка после обрыва продолжается с последнего целого куска', () {
    final file = File('${folder.path}/a.part');
    Mp4File(file).add(AacPiece.read(sound(4, 1), isWide: true));
    // Приложение убили посреди записи: и файл, и опись оборваны.
    file.writeAsBytesSync([1, 2, 3], mode: FileMode.append);
    File('${file.path}.list').writeAsStringSync('[1,2', mode: FileMode.append);
    final next = Mp4File(file);
    expect(next.count, 1);
    next
      ..add(AacPiece.read(sound(4, 2), isWide: true))
      ..finish();
    final bytes = file.readAsBytesSync(), body = find(bytes, 'mdat') + 12;
    expect(bytes.sublist(body, body + 80), [...List.filled(40, 1), ...List.filled(40, 2)]);
    expect(bytes.buffer.asByteData().getUint64(body - 8), 80 + 16);
    expect(find(bytes, 'moov'), body + 80 + 4);
    expect(folder.listSync(), hasLength(1));
  });

  group('закачка потока', () {
    var broken = 0;
    late List<String> asked;
    final web = MockClient((request) async {
      final path = request.url.path;
      asked.add(path);
      if (path == '/m') return http.Response.bytes(utf8.encode(master), 200);
      if (path.endsWith('/a') || path.endsWith('/v')) {
        return http.Response([for (var index = 0; index < 6; index++) '#EXTINF:5,\n$path/$index'].join('\n'), 200);
      }
      if (path.endsWith('/5') && broken-- > 0) return http.Response('', 403);
      final index = int.parse(path.split('/').last);
      return http.Response.bytes(path.contains('/v/') ? film(2, index * 2) : sound(2, index), 200);
    });
    SoundLibrary library() => SoundLibrary(folder, FakeDevice(), web, (id) async {
      final one = sourceOf(id, size: 9);
      return PlayableSource(info: one.info, url: Uri.parse('https://s.test/m'), agent: one.agent, isHls: true);
    }, pause: (_) async {});
    final usual = (TrackPull.step, DownloadTicks.step);
    setUp(() {
      (broken, asked) = (0, []);
      TrackPull.step = DownloadTicks.step = Duration.zero;
    });
    tearDown(() {
      TrackPull.step = usual.$1;
      DownloadTicks.step = usual.$2;
    });

    Future<void> settle(SoundLibrary library) async {
      for (var turn = 0; turn < 600 && library.isMoving; turn++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('отказ на куске не теряет начатого, звук и картинка целые', () async {
      broken = 1;
      final sounds = library(), parts = <double>[];
      sounds
        ..ticks.addListener(() => parts.add(sounds.progress('a') ?? 0))
        ..download(video('a'), withPicture: true);
      await settle(sounds);
      expect(sounds.problems, isEmpty);
      final saved = library()['a']!;
      expect((saved.file.path.split('.').last, saved.film != null), ('m4a', true));
      expect(find(saved.file.readAsBytesSync(), 'mp4a'), greaterThan(0));
      expect(find(saved.film!.readAsBytesSync(), 'avc1'), greaterThan(0));
      expect([...parts]..sort(), parts, reason: 'полоса не прыгает назад');
      expect(asked.where((path) => path.endsWith('234/xtags/own/a/0')), hasLength(1));
      expect(folder.listSync().where((file) => file.path.contains('.part')), isEmpty);
    });

    test('отмена не оставляет ни файла, ни описи', () async {
      final sounds = library();
      sounds.ticks.addListener(() {
        if ((sounds.progress('a') ?? 0) > 0.3 && sounds['a'] == null) sounds.cancel('a');
      });
      sounds.download(video('a'));
      await settle(sounds);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(folder.listSync().map((file) => file.uri.pathSegments.last), ['queue.plan']);
    });
  });

  testWidgets('каждый прошлый сбой попадает в журнал один раз', (tester) async {
    final device = FakeDevice()..fallen = [(at: 5, reason: 'первый\nlibEGL.so'), (at: 9, reason: 'второй')];
    final memory = SavedMap(File('${folder.path}/memory')), before = FlutterError.onError;
    final journal = Journal.shared = Journal(folder);
    for (var launch = 0; launch < 2; launch++) {
      final watch = AppWatch(device, memory);
      await tester.runAsync(watch.start);
      watch.didChangeAppLifecycleState(AppLifecycleState.paused);
      WidgetsBinding.instance.removeObserver(watch);
    }
    FlutterError.onError = before;
    Journal.shared = null;
    expect(journal.problems().map((record) => record.text.split(': ').last), ['второй', 'первый\nlibEGL.so']);
  });

  testWidgets('шаги прошлого закрытия попадают в журнал и в выдержку для сообщения', (tester) async {
    final device = FakeDevice()..goodbyes = ['0 система: смахнули из списка; плеер играл', 'обрывок'];
    final memory = SavedMap(File('${folder.path}/memory')), before = FlutterError.onError;
    final journal = Journal.shared = Journal(folder), watch = AppWatch(device, memory);
    await tester.runAsync(watch.start);
    watch.didChangeAppLifecycleState(AppLifecycleState.paused);
    WidgetsBinding.instance.removeObserver(watch);
    FlutterError.onError = before;
    Journal.shared = null;
    expect(journal.problems().single.text, '[close] 1970-01-01T00:00:00.000Z система: смахнули из списка; плеер играл');
    expect(journal.digest(), contains('смахнули'));
  });
}
