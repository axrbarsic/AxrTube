import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:axrtube/core/calm.dart';
import 'package:axrtube/downloads/hls_text.dart';
import 'package:axrtube/downloads/live_part.dart';
import 'package:axrtube/downloads/sound_library.dart';
import 'package:axrtube/downloads/track_pull.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

/// Кусок звука: один пакет ADTS.
final _sound = Uint8List.fromList([0xFF, 0xF1, 0x5C, 0x80, 17 >> 3, (17 & 7) << 5 | 0x1F, 0xFC, ...List.filled(10, 1)]);

void main() {
  late Directory folder;
  setUp(() => folder = temporaryFolder());
  tearDown(() => folder.deleteSync(recursive: true));

  group('в отдельном потоке', () {
    late HttpServer server;
    var refused = false, working = 0, most = 0;
    late List<int> counted;
    late PullTrack pull;
    late TrackJob job;
    late Calm calm;
    setUp(() async {
      refused = false;
      working = most = 0;
      counted = [];
      pull = TrackPull.apart(counted.add, calm = Calm());
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final path = request.uri.path, answer = request.response;
        if (path == '/list') {
          answer.write([for (var index = 0; index < 20; index++) '/$index'].join('\n'));
        } else if (refused && path == '/5') {
          answer.statusCode = 429;
        } else {
          most = max(most, ++working);
          await Future<void>.delayed(const Duration(milliseconds: 5));
          working--;
          answer.add(_sound);
        }
        await answer.close();
      });
      final list = Uri.parse('http://127.0.0.1:${server.port}/list');
      job = TrackJob(
        folder: folder.path,
        videoId: 'a',
        track: HlsTrack(list: list, codec: 'mp4a.40.2'),
        agent: 'x',
      );
    });
    tearDown(() => server.close(force: true));

    test('файл собран, байты посчитаны', () async {
      final parts = <double?>[];
      final path = await pull(job, (step) async {
        parts.add(step.part);
        return 4;
      });
      expect(File(path!).lengthSync(), greaterThan(200));
      expect((parts.first, parts.last), (null, 1));
      expect(counted.fold(0, (sum, bytes) => sum + bytes), 20 * _sound.length);
    });

    test('пока листают, качает в одну руку, а потом во все', () async {
      calm.follow(isBusy: true);
      Future<int> hands(PullStep step) async => 4;
      expect(await pull(job, hands), isNotNull);
      expect(most, 1);
      calm.follow(isBusy: false);
      File('${folder.path}/a.hls-${job.track.name}-20.part').deleteSync();
      await pull(job, hands);
      expect(most, 4);
    });

    test('остановка сразу, файла нет', () async {
      expect(await pull(job, (_) async => 0), isNull);
      expect(counted, [0]);
    });

    test('ошибка доезжает со своим родом', () async {
      refused = true;
      await expectLater(
        pull(job, (_) async => 4),
        throwsA(isA<HttpFailure>().having((error) => error.status, 'код', 429)),
      );
      await expectLater(pull(job, (_) => throw const NoSpace(5)), throwsA(isA<NoSpace>()));
      await server.close(force: true);
      await expectLater(pull(job, (_) async => 4), throwsA(predicate<Object>(isOffline)));
    });
  });

  testWidgets('проценты перестраивают только свою подпись', (tester) async {
    final library = SoundLibrary(
      folder,
      FakeDevice(),
      MockClient((_) async => http.Response('', 404)),
      (_) => Future.any([]),
      pause: (_) async {},
    )..download(video('a'));
    await tester.pump();
    expect(library.isActive('a'), isTrue);
    var lists = 0, parts = 0;
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: library,
        builder: (_, _) {
          lists++;
          return LivePart(
            library: library,
            videoId: 'a',
            builder: (_, _) {
              parts++;
              return const SizedBox.shrink();
            },
          );
        },
      ),
    );
    library.ticks.tick();
    library.ticks.tick();
    await tester.pump();
    expect((lists, parts), (1, 2), reason: 'второй сигнал подряд пропущен');
    library.dispose();
  });
}
