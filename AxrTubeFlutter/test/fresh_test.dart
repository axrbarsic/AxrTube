import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/downloads/fresh_sounds.dart';
import 'package:axrtube/downloads/overview.dart';
import 'package:axrtube/downloads/pace.dart';
import 'package:axrtube/downloads/sound_library.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

Video aged(String id, String published, {bool isShort = false}) =>
    Video(id: id, title: id, duration: const Duration(minutes: 10), published: published, isShort: isShort);

void main() {
  late Directory folder;
  late FakeDevice device;
  late FakePlayer player;
  late SoundLibrary library;
  late Playback playback;
  late SavedMap memory;
  var refuses = false;
  Object? refusal;
  var asked = <String>[];

  setUp(() {
    (folder, device, player, refuses, asked) = (temporaryFolder(), FakeDevice(), FakePlayer(), false, []);
    refusal = null;
    memory = SavedMap(File('${folder.path}/settings'));
    final client = MockClient((request) async {
      if (refuses) return http.Response('', 403);
      return http.Response.bytes([1, 2, 3], 206, headers: {'content-range': 'bytes 0-2/3'});
    });
    library = SoundLibrary(Directory('${folder.path}/sounds'), device, client, (id) async {
      asked.add(id);
      if (refusal case final error?) throw error;
      return sourceOf(id, size: 3);
    }, pause: (_) async {});
    playback = Playback(
      player: player,
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async => sourceOf(id),
      saved: (id) => library[id],
      sponsorsOf: (_, _) async => const [],
      memory: memory,
      settings: Settings(memory),
      pageOf: (_) async => const WatchPage(),
    );
  });
  tearDown(() => folder.deleteSync(recursive: true));

  FreshSounds fresh(List<Video> videos) => FreshSounds(
    feed: ({after}) async => VideoPage(videos),
    library: library,
    playback: playback,
    device: device,
    memory: memory,
  );

  Future<void> settle() async {
    for (var turn = 0; turn < 200 && library.isMoving; turn++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  }

  Set<String> ids() => {for (final sound in library.saved) sound.video.id};

  test('берёт только свежие ролики, удалённое второй раз не качает', () async {
    final videos = [aged('new', '5h ago'), aged('old', '5 days ago'), aged('short', '1h ago', isShort: true)];
    await fresh(videos).run();
    await settle();
    expect(ids(), {'new'});
    expect(library['new']!.isFresh, isTrue);
    library.remove('new');
    await fresh(videos).run();
    await settle();
    expect(ids(), isEmpty);
  });

  test('платная сеть, мало места и выключатель останавливают', () async {
    final videos = [aged('new', '5h ago')];
    device.unmetered = false;
    await fresh(videos).run();
    device.unmetered = true;
    device.free = 1 << 30;
    await fresh(videos).run();
    device.free = 10 << 30;
    await (fresh(videos)..isOn = false).run();
    expect(library.waiting, isEmpty);
    expect(asked, isEmpty);
    await (fresh(videos)..isOn = true).run();
    await settle();
    expect(ids(), {'new'});
  });

  test('после трёх отказов подряд новинки не просим', () async {
    refuses = true;
    await fresh([for (var index = 0; index < 10; index++) aged('v$index', '5h ago')]).run();
    await settle();
    expect(asked.toSet(), {'v0', 'v1', 'v2'});
  });

  test('подозрение в роботе даёт долгую паузу, и каждый раз она длиннее', () {
    var now = DateTime(2026);
    final pace = DownloadPace(now: () => now);
    expect((pace.quiet, pace.retryIn, pace.turn()), (null, const Duration(minutes: 5), Duration.zero));
    expect(pace.turn(), const Duration(milliseconds: 1500));
    for (final minutes in [10, 20, 40, 80, 120, 120]) {
      pace.failed(const Suspected());
      expect(pace.retryIn, Duration(minutes: minutes));
      now = now.add(Duration(minutes: minutes));
      expect(pace.quiet, null);
    }
    for (var time = 0; time < 5; time++) {
      pace.succeeded();
    }
    for (var time = 0; time < 3; time++) {
      pace.failed(const HttpFailure(403));
    }
    expect(pace.quiet, null);
    pace.failed(const HttpFailure(403));
    expect(pace.quiet, const Duration(minutes: 10));
  });

  test('заподозрил робота — молчит вся очередь, а просьба человека проверяет, не отпустило ли', () async {
    refusal = const Suspected();
    device.unmetered = false;
    for (var index = 0; index < 10; index++) {
      library.download(video('v$index'));
    }
    await settle();
    expect(asked, ['v0'], reason: 'остальные девять ждут, а не спрашивают по одному');
    library.retry(isAsked: true);
    await settle();
    expect(asked, hasLength(2), reason: 'нажатие спрашивает один раз');
    // Перезапуск приложения запрета не снимает и сам YouTube не спрашивает.
    final again = SoundLibrary(
      Directory('${folder.path}/sounds'),
      device,
      MockClient((_) async => http.Response('', 500)),
      (id) {
        fail('спросили $id во время паузы');
      },
      pause: (_) async {},
    )..resume();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(again.waiting, hasLength(10));
    expect(DownloadOverview.of(again)!.status, matches(r'^Пауза до \d+:\d\d, YouTube просит подождать$'));
    again.dispose();
    refusal = null;
    library.retry(isAsked: true);
    await settle();
    expect(ids(), hasLength(10), reason: 'YouTube ответил, очередь пошла дальше');
  });

  test('кнопка проверяет, не отпустило ли, и когда ждут одни новинки', () async {
    refusal = const Suspected();
    await fresh([for (var index = 0; index < 5; index++) aged('v$index', '5h ago')]).run();
    await settle();
    // Паузы между вопросами здесь мгновенные, поэтому трое успевают спросить вместе.
    expect(asked, hasLength(3));
    expect(library.quietUntil, isNotNull);
    refusal = null;
    library.retry(isAsked: true);
    await settle();
    expect(ids(), hasLength(5));
  });

  test('первые ролики подряд, дальше по одному в пятнадцать секунд, а человек обгоняет новинки', () {
    final now = DateTime(2026), pace = DownloadPace(now: () => now);
    final fresh = [for (var index = 0; index < 8; index++) pace.turn(isFresh: true).inMilliseconds];
    expect(fresh, [0, 1500, 3000, 4500, 6000, 7500, 15000, 30000]);
    expect(pace.turn(), const Duration(seconds: 9));
  });

  test('после обрыва связи закачка берётся за дело, как только приложение снова на экране', () async {
    refusal = const SocketException('Bad file descriptor');
    library.download(video('a'));
    await settle();
    expect(library.problems['a'], 'Нет связи. Проверьте интернет и повторите.');
    refusal = null;
    library.wokeUp();
    await settle();
    expect(ids(), {'a'});
  });

  test('открывающемуся ролику закачки уступают сеть', () async {
    expect(playback.needsNetwork, isFalse);
    final opening = playback.open(video('a'));
    expect(playback.needsNetwork, isTrue);
    await opening;
    player.say(const PlayerState(videoId: 'a', isLoading: true));
    expect(playback.needsNetwork, isTrue);
    await playback.close();
    expect(playback.needsNetwork, isFalse);
  });

  test('просьба человека идёт первой и работает на любой сети', () async {
    device.unmetered = false;
    library
      ..download(video('fresh1'), isFresh: true)
      ..download(video('fresh2'), isFresh: true)
      ..download(video('mine'));
    await settle();
    expect(ids(), {'mine'});
  });

  test('прослушанное и старое уходит, оставленное насовсем — нет', () async {
    final sounds = fresh([aged('heard', '1h ago'), aged('kept', '1h ago'), aged('later', '1h ago')]);
    await sounds.run();
    await settle();
    library.download(video('kept'));
    await playback.open(video('heard'));
    player.say(const PlayerState(videoId: 'heard', isEnded: true));
    await playback.close();
    await sounds.run();
    expect(ids(), {'kept', 'later'});
    await sounds.run(at: DateTime.now().add(const Duration(days: 8)));
    expect(ids(), {'kept'});
  });
}
