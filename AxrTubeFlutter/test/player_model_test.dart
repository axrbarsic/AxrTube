import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/player/play_queue.dart';
import 'package:axrtube/player/sponsor_skipper.dart';
import 'package:axrtube/player/sponsors.dart';
import 'package:axrtube/player/touch.dart';
import 'package:axrtube/player/traffic.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late Directory folder;
  late SavedMap memory;
  setUp(() {
    folder = temporaryFolder();
    memory = SavedMap(File('${folder.path}/settings'));
  });
  tearDown(() => folder.deleteSync(recursive: true));

  test('ползунок едет за пальцем без скачка, касание переносит точно', () {
    final near = ScrubGrip(finger: 110, knob: 100);
    expect(near.fraction(112, 200), 112 / 200);
    expect(near.fraction(130, 200), 120 / 200);
    final far = ScrubGrip(finger: 180, knob: 100);
    expect((far.fraction(180, 200), far.fraction(400, 200)), (0.9, 1));
  });

  test('касания у края складываются, смена стороны и пауза начинают заново', () {
    final seek = TapSeek();
    Duration at(int milliseconds) => Duration(milliseconds: milliseconds);
    expect(seek.add(at(0), isForward: true), 10);
    expect(seek.add(at(500), isForward: true), 20);
    expect(seek.add(at(900), isForward: false), -10);
    expect((seek.isRunning(at(1600)), seek.isRunning(at(1800))), (true, false));
    expect(seek.add(at(3000), isForward: false), -10);
  });

  test('трафик: скорость за секунду, новый ролик считается заново', () {
    final traffic = Traffic(), start = DateTime(2026);
    DateTime at(int milliseconds) => start.add(Duration(milliseconds: milliseconds));
    traffic
      ..record(0, at(0))
      ..record(100000, at(1000))
      ..record(200000, at(2000));
    expect(traffic.speed(at(2000)), closeTo(100000, 12000));
    expect((traffic.total, traffic.speed(at(4000)), traffic.isQuiet(at(4000))), (200000, 0, false));
    expect(traffic.isQuiet(at(40000)), isTrue);
    traffic
      ..restart()
      ..record(500, at(41000));
    expect(traffic.total, 500);
    expect((Traffic.kilobytes(12345678), Traffic.bytes(1234567)), ('12\u202F346 КБ', '1,2 МБ'));
    expect((Traffic.scaleTop(0), Traffic.scaleTop(120000)), (50000, 200000));
  });

  test('очередь переживает перезапуск и держит место', () {
    final queue = PlayQueue(memory)..replace([video('a'), video('b'), video('c')], at: 1);
    expect((queue.next?.id, queue.add(video('a')), queue.videos.length), ('c', true, 3));
    queue.remove(0);
    expect((queue.place, queue.next?.id), (0, 'c'));
    expect(PlayQueue(memory).videos.map((video) => video.id), ['b', 'c']);
    queue.clear();
    expect((PlayQueue(memory).videos.length, queue.place), (0, null));
  });

  test('вставки: пропустить, предложить или не трогать', () async {
    Sponsor part(int start, int end, SponsorKind kind) =>
        (start: Duration(seconds: start), end: Duration(seconds: end), kind: kind);
    final settings = Settings(memory), parts = [part(10, 20, SponsorKind.sponsor), part(30, 40, SponsorKind.intro)];
    final skipper = SponsorSkipper(settings, (_, _) async => parts);
    await skipper.show(video('a'));
    expect(skipper.check(const Duration(seconds: 12)), const Duration(seconds: 20));
    // Вернулись во вставку вручную: второй раз она не пропускается.
    expect(skipper.check(const Duration(seconds: 12)), isNull);
    expect(skipper.check(const Duration(seconds: 31)), isNull);
    expect(skipper.offer?.kind, SponsorKind.intro);
    expect((skipper.accept(), skipper.offer), (const Duration(seconds: 40), null));
    settings.shortestSponsor = 20;
    await skipper.show(video('b'));
    expect(skipper.parts, isEmpty);
  });
}
