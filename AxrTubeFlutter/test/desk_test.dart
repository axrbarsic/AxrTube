import 'dart:io';

import 'package:axrtube/app/pages.dart';
import 'package:axrtube/app/services.dart';
import 'package:axrtube/feed/card_grid.dart';
import 'package:axrtube/feed/video_card.dart';
import 'package:axrtube/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'torrents_test.dart' show PaperTorrents;

/// Окно на Mac: разделы сбоку, сетка, клавиши и ничего лишнего с телефона.
void main() {
  late Directory folder;
  late FakePlayer player;
  late Services services;
  setUpAll(loadFonts);
  setUp(() {
    folder = temporaryFolder();
    player = FakePlayer();
    services = Services(device: FakeDevice(folder), player: player, client: fakeTube, folder: folder)
      ..isDesk = true
      ..settings.showShorts = false
      ..openShop(PaperTorrents());
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AxrTubeApp(services: services));
    await tester.pumpAndSettle();
  }

  test('на телефоне одна карточка в ряд, в широком окне больше', () {
    expect((columnsFor(440), columnsFor(1068), columnsFor(2300)), (1, 3, 6));
  });

  testWidgets('в меню только просмотр, тема светлая', (tester) async {
    await start(tester);
    for (final tab in AppTab.desk) {
      expect(find.text(tab.title), findsWidgets);
    }
    expect(find.text('Shorts'), findsNothing);
    expect(find.text('Скачанное'), findsNothing);
    expect(Theme.of(tester.element(find.text('Фильмы').first)).brightness, Brightness.light);
    expect(find.byType(CardGrid), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ролик открывается, пробел ставит на паузу, Esc возвращает в ленту', (tester) async {
    await start(tester);
    await tester.tap(find.byType(VideoCard).first);
    await tester.pumpAndSettle();
    expect(services.isPlayerOpen, isTrue);
    expect(find.text('Далее'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final toggles = player.toggles;
    await tester.sendKeyEvent(LogicalKeyboardKey.space, physicalKey: PhysicalKeyboardKey.space);
    expect(player.toggles, toggles + 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(services.isPlayerOpen, isFalse);
  });

  testWidgets('раздел «Фильмы» показывает раздачи', (tester) async {
    await start(tester);
    services.pages.select(AppTab.films);
    await tester.pumpAndSettle();
    expect(find.text('Сериал'), findsOneWidget);
    expect(find.text('Выбрать файл'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
