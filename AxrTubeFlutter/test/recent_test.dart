import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/watch/recent.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'tv_test.dart' show Room;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Room room;
  late Recent recent;
  late DateTime now;
  late File file;
  setUp(() {
    now = DateTime(2026, 12, 28);
    room = Room();
    file = File('${room.folder.path}/recent-test.json');
    recent = Recent(
      room.services.playback,
      room.services.settings,
      SavedMap(file),
      last: room.services.recent.last,
      now: () => now,
    );
  });

  Future<void> watch(String id) async {
    now = now.add(const Duration(minutes: 1));
    await room.services.playback.open(video(id, title: id));
    room.player.say(PlayerState(videoId: id, isPlaying: true, position: const Duration(seconds: 1)));
    await pumpEventQueue();
  }

  List<String> merged(List<String> site) => [
    for (final one in recent.into([for (final id in site) video(id, title: id)])) one.id,
  ];

  test('просмотренное сразу наверху и переживает перезапуск', () async {
    await watch('a');
    await watch('b');
    expect(merged(['x', 'y']), ['b', 'a', 'x', 'y']);
    recent = Recent(room.services.playback, room.services.settings, SavedMap(file), last: room.services.recent.last);
    expect(merged([]), ['b', 'a']);
  });

  test('место подсказывают общие ролики, повторов нет', () async {
    for (final id in ['a', 'b', 'c']) {
      await watch(id);
    }
    // «x» смотрели на другом устройстве уже после «b».
    expect(merged(['x', 'b', 'y']), ['x', 'c', 'b', 'a', 'y']);
    expect(merged(['c', 'b', 'a']), ['c', 'b', 'a']);
    await watch('a');
    expect(merged(['c', 'b', 'a', 'y']), ['a', 'c', 'b', 'y']);
  });

  test('открытое, но не сыгравшее, фильмы и выключенная история не запоминаются', () async {
    await room.services.playback.open(video('a', title: 'a'));
    await watch('film-1');
    room.services.settings.keepsHistory = false;
    await watch('b');
    expect(merged([]), isEmpty);
    room.services.settings.keepsHistory = true;
    await watch('c');
    recent.forget('c');
    expect(merged([]), isEmpty);
  });
}
