import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/downloads/saved_sound.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/player/receiver.dart';
import 'package:axrtube/player/receiver_button.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late Directory folder;
  late FakePlayer player;
  setUp(() => (folder, player) = (temporaryFolder(), FakePlayer()));
  tearDown(() => folder.deleteSync(recursive: true));

  Playback playback({bool isCombat = false}) {
    final memory = SavedMap(File('${folder.path}/settings.json')), settings = Settings(memory);
    settings.combatMode = isCombat;
    final file = File('${folder.path}/a.m4a')..writeAsStringSync('звук');
    final film = File('${folder.path}/a.film')..writeAsStringSync('кадры');
    return Playback(
      player: player,
      settings: settings,
      pageOf: (_) async => const WatchPage(),
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async => PlayableSource(
        info: sourceOf(id).info,
        url: Uri.parse('https://media.test/$id.m3u8'),
        agent: 'agent',
        isHls: true,
      ),
      saved: (id) => SavedSound(video: video(id), file: file, film: film, size: 8, savedAt: DateTime(2026)),
      sponsorsOf: (_, _) async => const [],
      memory: memory,
    );
  }

  PlayerState at(Receiver? receiver) => PlayerState(
    videoId: 'a',
    isPlaying: true,
    position: const Duration(seconds: 90),
    duration: const Duration(minutes: 10),
    receiver: receiver,
  );

  test('скачанный ролик для телевизора один раз открывается из сети с того же места', () async {
    final model = playback();
    await model.open(video('a'));
    expect(player.urls.single.isScheme('file'), isTrue);
    player.say(at(const Receiver(ReceiverStage.preparing, '')));
    await pumpEventQueue();
    expect(player.urls.last, Uri.parse('https://media.test/a.m3u8'));
    expect(player.starts.last, const Duration(seconds: 90));
    player.say(at(const Receiver(ReceiverStage.playing, 'TV')));
    await pumpEventQueue();
    expect(player.urls, hasLength(2));
    model.dispose();
  });

  test('в боевом режиме на телевизор идёт скачанный звук', () async {
    final model = playback(isCombat: true);
    await model.open(video('a'));
    player.say(at(const Receiver(ReceiverStage.connecting, 'TV')));
    await pumpEventQueue();
    expect(player.urls.single.isScheme('file'), isTrue);
    model.dispose();
  });

  test('о молчащем телевизоре говорится один раз и по имени', () {
    final said = <String>[], hints = ReceiverHints(said.add);
    const silent = Receiver(ReceiverStage.silent, 'TV');
    hints
      ..see(null)
      ..see(silent)
      ..see(silent);
    expect(said.single, contains('«TV»'));
    hints
      ..see(null)
      ..see(silent);
    expect(said, hasLength(2));
  });

  testWidgets('отказ телевизора виден, и касание пробует снова', (tester) async {
    final model = playback();
    player.say(at(Receiver.read({'stage': 'failed', 'name': 'TV'})));
    await tester.pumpWidget(
      MaterialApp(
        home: Material(child: ReceiverNote(playback: model)),
      ),
    );
    await tester.tap(find.text('«TV» не показывает · Повторить'));
    await tester.pump(const Duration(seconds: 1));
    expect(player.receiverRetries, 1);
    model.dispose();
  });
}
