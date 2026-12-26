import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/downloads/heard.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  test('удалять можно только прослушанное, а не перемотанное, и только после ухода с ролика', () async {
    final folder = temporaryFolder(), player = FakePlayer(), heard = <String>[];
    addTearDown(() => folder.deleteSync(recursive: true));
    final memory = SavedMap(File('${folder.path}/s.json')), notes = SavedMap(File('${folder.path}/heard.json'));
    final playback = Playback(
      player: player,
      settings: Settings(memory),
      pageOf: (_) async => const WatchPage(),
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async => sourceOf(id),
      saved: (_) => null,
      sponsorsOf: (_, _) async => const [],
      memory: memory,
    );
    var clock = DateTime(2026);
    Heard(playback, notes, isSaved: (_) => true, onHeard: heard.add, now: () => clock);

    void play(String id, int from, int to) {
      for (var second = from; second <= to; second++) {
        clock = clock.add(const Duration(seconds: 1));
        player.say(
          PlayerState(
            videoId: id,
            isPlaying: true,
            position: Duration(seconds: second),
            duration: const Duration(seconds: 100),
          ),
        );
      }
    }

    await playback.open(video('a'));
    play('a', 0, 40);
    play('a', 95, 99);
    await playback.open(video('b'));
    expect(heard, isEmpty);
    // Прослушанное раньше помнится, недостающее добирается.
    await playback.open(video('a'));
    play('a', 38, 95);
    expect(heard, isEmpty, reason: 'ролик ещё играет');
    await playback.open(video('b'));
    expect(heard, ['a']);
    expect(notes['a'], isNull);
  });
}
