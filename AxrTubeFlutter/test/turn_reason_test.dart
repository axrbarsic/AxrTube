import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/journal/journal.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late Directory folder;
  setUp(() {
    folder = temporaryFolder();
    Journal.shared = Journal(Directory('${folder.path}/journal'));
  });
  tearDown(() {
    Journal.shared = null;
    folder.deleteSync(recursive: true);
  });

  test('журнал говорит, кто сменил ролик: палец, внешняя кнопка или конец прежнего', () async {
    final memory = SavedMap(File('${folder.path}/settings.json')), player = FakePlayer();
    final model = Playback(
      player: player,
      settings: Settings(memory),
      pageOf: (_) async => WatchPage(related: [video('d')]),
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async => sourceOf(id),
      saved: (_) => null,
      sponsorsOf: (_, _) async => const [],
      memory: memory,
    );
    final list = [video('a'), video('b'), video('c')];
    await model.open(list.first, from: list);
    player.say(const PlayerState(videoId: 'a', isEnded: true));
    await pumpEventQueue();
    player.turning.add(true);
    await pumpEventQueue();
    // Очередь кончилась: следующий берётся из похожих, причина та же.
    player.turning.add(true);
    await pumpEventQueue();
    player.turning.add(false);
    await pumpEventQueue();
    await model.retry();
    expect(player.opened, ['a', 'b', 'c', 'd', 'c', 'c']);
    final told = [
      for (final line in Journal.shared!.text().split('\n'))
        if (line.contains('[open]')) line,
    ];
    const reasons = [
      TurnReason.hand,
      TurnReason.ended,
      TurnReason.outside,
      TurnReason.outside,
      TurnReason.outside,
      TurnReason.again,
    ];
    expect(told.length, reasons.length);
    for (final (place, reason) in reasons.indexed) {
      expect(told[place], contains(reason));
    }
  });
}
