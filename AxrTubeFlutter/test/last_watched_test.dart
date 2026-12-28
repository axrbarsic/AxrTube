import 'dart:async';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/player/receiver.dart';
import 'package:axrtube/player/resume_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'pulse_test.dart' show PulseTorrents, SharpDevice;
import 'shots.dart';

void main() {
  setUpAll(loadFonts);
  final folder = temporaryFolder();
  tearDownAll(() => folder.deleteSync(recursive: true));

  /// Каждый раз приложение как после вылета: прежнее никто не закрывал.
  (Services, FakePlayer) launch() {
    final player = FakePlayer(), device = SharpDevice(folder)..free = 21 << 30;
    return (
      Services(device: device, player: player, client: fakeTube, folder: folder)..openShop(PulseTorrents()),
      player,
    );
  }

  void play(FakePlayer player, String id, int seconds, {bool isPlaying = true, bool isEnded = false}) => player.say(
    PlayerState(
      videoId: id,
      isPlaying: isPlaying,
      isEnded: isEnded,
      position: Duration(seconds: seconds),
      duration: const Duration(minutes: 49),
    ),
  );

  Future<void> show(WidgetTester tester, Services services) async {
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AxrTubeApp(key: UniqueKey(), services: services));
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('после вылета фильм из раздачи продолжается одним касанием', (tester) async {
    final (before, player) = launch();
    await show(tester, before);
    expect(find.byType(ResumeCard), findsNothing, reason: 'первый запуск');
    final torrent = before.films!.torrents.all.first;
    unawaited(before.films!.play(torrent, torrent.films[2]));
    await tester.pump(const Duration(milliseconds: 500));
    final id = before.playback.current!.id;
    play(player, id, 1200);
    play(player, id, 1454);
    before.calm.flush();

    // Вылет: ни паузы, ни закрытия не было.
    final (after, second) = launch();
    await show(tester, after);
    expect(find.text('Продолжить с 24:14 из 49:00'), findsOneWidget);
    await shoot(tester, 'resume');
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump(const Duration(milliseconds: 600));
    expect(after.playback.current?.id, id);
    expect(second.starts.last, const Duration(seconds: 1454));
    expect(after.playback.queue.next, isNotNull, reason: 'следующие серии тоже вернулись');
    expect(find.byType(ResumeCard), findsNothing);
    await after.playback.close();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ResumeCard), findsNothing, reason: 'закрытое сейчас не навязываем');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('ролик YouTube тоже, а досмотренный и отвергнутый не предлагается', (tester) async {
    var (services, player) = launch();
    Future<void> watch(int seconds, {bool isEnded = false}) async {
      unawaited(services.playback.open(video('a')));
      await tester.pump(const Duration(seconds: 3));
      play(player, 'a', seconds, isPlaying: !isEnded, isEnded: isEnded);
      services.calm.flush();
    }

    await watch(700);
    (services, player) = launch();
    expect((services.recent.last.offer?.id, services.recent.last.position.inSeconds), ('a', 700));
    await watch(2939, isEnded: true);
    (services, player) = launch();
    expect(services.recent.last.offer, isNull);
    await watch(60);
    (services, player) = launch();
    services.recent.last.dismiss();
    services.calm.flush();
    (services, player) = launch();
    expect(services.recent.last.offer, isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('телевизор ушёл дальше, пока телефон спал: берём его место', (tester) async {
    final (before, player) = launch();
    unawaited(before.playback.open(video('a')));
    await tester.pump(const Duration(seconds: 3));
    play(player, 'a', 300);
    before.calm.flush();
    final (after, _) = launch();
    final last = after.recent.last, now = DateTime.now().millisecondsSinceEpoch;
    Map<String, Object?> told(String id, int seconds, int seen) => {
      'video': {'id': id},
      'position': seconds * 1000,
      'seen': seen,
    };
    last
      ..hear(told('b', 900, now + 5000))
      ..hear(told('a', 200, now - 60000));
    expect(last.position.inSeconds, 300, reason: 'другой ролик и старая запись не в счёт');
    last.hear(told('a', 1500, now + 5000));
    expect((last.position.inSeconds, after.playback.places['a'].inSeconds), (1500, 1500));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('при показе на телевизоре место пишется по ходу, без паузы', (tester) async {
    final (before, player) = launch();
    unawaited(before.playback.open(video('tv')));
    await tester.pump(const Duration(seconds: 3));
    for (final seconds in [100, 130]) {
      player.say(
        PlayerState(
          videoId: 'tv',
          isPlaying: true,
          position: Duration(seconds: seconds),
          duration: const Duration(minutes: 49),
          receiver: const Receiver(ReceiverStage.playing, 'Телевизор', isApp: true),
        ),
      );
    }
    before.calm.flush();
    final (after, _) = launch();
    expect((after.playback.places['tv'].inSeconds, after.recent.last.position.inSeconds), (130, 130));
    await tester.pump(const Duration(seconds: 5));
  });
}
