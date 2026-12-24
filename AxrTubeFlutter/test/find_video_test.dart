import 'dart:async';

import 'package:axrtube/home/find_video_model.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/youtube/player_info.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakePlayer implements Player {
  final opened = <String>[];
  final _states = StreamController<PlayerState>.broadcast(sync: true);

  void say(PlayerState state) => _states.add(state);

  @override
  Stream<PlayerState> get states => _states.stream;
  @override
  Stream<List<double>> get spectrum => const Stream.empty();
  @override
  Future<void> open(PlayableSource source) async => opened.add(source.info.title);
  @override
  Future<void> toggle() async {}
  @override
  Future<void> seek(Duration position) async {}
}

PlayableSource named(String title) => PlayableSource(
  info: PlayerInfo(
    videoId: 'x',
    title: title,
    channel: 'Канал',
    duration: const Duration(minutes: 3),
    isLive: false,
    hls: null,
    formats: const [],
  ),
  url: Uri.parse('https://media.test/1'),
  agent: '',
  isHls: false,
);

void main() {
  test('опоздавший ответ не перебивает новый ролик', () async {
    final waiting = <String, Completer<PlayableSource>>{};
    final player = FakePlayer();
    final model = FindVideoModel((id, {audioOnly = false}) => (waiting[id] = Completer()).future, player);
    final first = model.play('aaaaaaaaaaa'), second = model.play('bbbbbbbbbbb');
    waiting['bbbbbbbbbbb']!.complete(named('Новый'));
    await second;
    waiting['aaaaaaaaaaa']!.complete(named('Старый'));
    await first;
    expect(player.opened, ['Новый']);
    expect(model.source?.info.title, 'Новый');
  });

  test('ошибка плеера видна человеку', () {
    final player = FakePlayer();
    final model = FindVideoModel((id, {audioOnly = false}) async => named('Песня'), player);
    player.say(const PlayerState(error: 'ERROR_CODE_IO'));
    expect(model.problem, contains('ERROR_CODE_IO'));
  });

  testWidgets('экран объясняет плохую ссылку и включает хорошую', (tester) async {
    final player = FakePlayer();
    await tester.pumpWidget(
      AxrTubeApp(model: FindVideoModel((id, {audioOnly = false}) async => named('Песня'), player)),
    );
    await tester.enterText(find.byType(TextField), 'чепуха');
    await tester.tap(find.text('Слушать'));
    await tester.pump();
    expect(find.text('Это не похоже на ссылку YouTube'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'youtu.be/dQw4w9WgXcQ');
    await tester.tap(find.text('Слушать'));
    await tester.pumpAndSettle();
    expect(find.text('Песня'), findsOneWidget);
    expect(player.opened, ['Песня']);
  });
}
