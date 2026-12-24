import 'dart:async';

import 'package:axrtube/home/find_video_model.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/youtube/player_info.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PlayableSource named(String title) => PlayableSource(
  info: PlayerInfo(
    videoId: 'x',
    title: title,
    channel: 'Канал',
    duration: Duration.zero,
    isLive: false,
    hls: null,
    formats: const [],
  ),
  url: Uri.parse('https://media.test/1'),
  agent: '',
  isHls: false,
);

void main() {
  test('опоздавший ответ не заменяет новый', () async {
    final waiting = <String, Completer<PlayableSource>>{};
    final model = FindVideoModel((id, {audioOnly = false}) => (waiting[id] = Completer()).future);
    final first = model.find('aaaaaaaaaaa'), second = model.find('bbbbbbbbbbb');
    waiting['bbbbbbbbbbb']!.complete(named('Новый'));
    await second;
    waiting['aaaaaaaaaaa']!.complete(named('Старый'));
    await first;
    expect(model.source?.info.title, 'Новый');
  });

  testWidgets('экран показывает найденный ролик и ошибку в ссылке', (tester) async {
    await tester.pumpWidget(AxrTubeApp(model: FindVideoModel((id, {audioOnly = false}) async => named('Песня'))));
    await tester.enterText(find.byType(TextField), 'чепуха');
    await tester.tap(find.text('Найти звук'));
    await tester.pumpAndSettle();
    expect(find.text('Это не похоже на ссылку YouTube'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'youtu.be/dQw4w9WgXcQ');
    await tester.tap(find.text('Найти звук'));
    await tester.pumpAndSettle();
    expect(find.text('Песня'), findsOneWidget);
  });
}
