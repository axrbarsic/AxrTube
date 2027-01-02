import 'dart:io';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/axr/axr_settings.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/player/player_screen.dart';
import 'package:axrtube/settings/settings_screen.dart';
import 'package:axrtube/transcript/transcript_style.dart';
import 'package:axrtube/watch/watch_details.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:axrtube/update/app_update.dart';
import 'package:axrtube/transcript/spoken_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'shots.dart';

void main() {
  late Directory folder;
  late FakePlayer player;
  late FakeDevice device;
  late Services services;
  setUpAll(loadFonts);
  setUp(() {
    folder = temporaryFolder();
    (player, device) = (FakePlayer(), FakeDevice(folder));
    services = Services(device: device, player: player, client: fakeTube, folder: folder);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AxrTubeApp(services: services));
    expect((services.device as FakeDevice).screens, [true], reason: 'экран не гаснет, пока приложение открыто');
    await tester.pumpAndSettle();
  }

  Finder button(String label) => find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}(\n|\$)'));

  /// Нажимает кнопку по её имени для экранного диктора.
  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(button(label).last);
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester) async {
    await press(tester, 'Поиск');
    await tester.enterText(find.byType(TextField), 'дж');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('джаз'));
    await tester.pumpAndSettle();
  }

  Future<void> openSecond(WidgetTester tester) async {
    await search(tester);
    await tester.tap(find.text(titles[1]));
    await tester.pumpAndSettle();
  }

  PlayerState at(int second, {bool isPlaying = false}) => PlayerState(
    videoId: 'video000001',
    isPlaying: isPlaying,
    position: Duration(seconds: second),
    buffered: Duration(seconds: second + 200),
    duration: const Duration(minutes: 10),
    traffic: 1234567,
  );

  /// Счётчик трафика тикает по настоящим часам, поэтому полного покоя не ждём.
  Future<void> settle(WidgetTester tester) async {
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Одно касание видео: плеер ждёт, не станет ли оно двойным.
  Future<void> showControls(WidgetTester tester) async {
    await tester.tapAt(const Offset(60, 120));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Плеер на весь экран: видно подробности под видео.
  final page = find.byType(PlayerScreen);

  testWidgets('без входа Главная показывает ленту', (tester) async {
    await start(tester);
    expect(find.text(titles[0]), findsOneWidget);
    await shoot(tester, 'home');
  });

  testWidgets('поиск, плеер с кнопками, свернуть и закрыть', (tester) async {
    await start(tester);
    await search(tester);
    await shoot(tester, 'search');
    await tester.tap(find.text(titles[1]));
    await tester.pumpAndSettle();
    expect(player.opened, ['video000001']);
    expect(page, findsOneWidget);
    player.say(at(130));
    await tester.pumpAndSettle();
    await shoot(tester, 'player');
    await showControls(tester);
    expect(find.textContaining('2:10', findRichText: true), findsOneWidget);
    await shoot(tester, 'player_controls');
    await press(tester, 'Свернуть');
    expect((page.evaluate().length, services.playback.current?.id), (0, 'video000001'));
    await shoot(tester, 'mini_player');
    await press(tester, 'Закрыть');
    expect((player.stops, services.playback.current), (1, null));
  });

  testWidgets('описание, похожие и канал из плеера', (tester) async {
    await start(tester);
    await openSecond(tester);
    await tester.tap(find.textContaining('...ещё', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('Показать текст видео'), findsOneWidget);
    await shoot(tester, 'description');
    await tester.tap(button('Закрыть').last);
    await tester.pumpAndSettle();
    expect(find.text('Показать текст видео'), findsNothing);
    await tester.tap(find.descendant(of: page, matching: find.text('Канал 2')).first);
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(find.text('1,2 млн подписчиков'), findsOneWidget);
    await shoot(tester, 'channel');
    await tester.tap(find.text('Главная'));
    await tester.pumpAndSettle();
    expect(find.text('1,2 млн подписчиков'), findsNothing);
  });

  testWidgets('боевой режим: стенограмма идёт за голосом и перематывает', (tester) async {
    services.settings
      ..combatMode = true
      ..transcriptStyle = TranscriptStyle.calm;
    await start(tester);
    await shoot(tester, 'combat_home');
    await search(tester);
    await tester.tap(find.text(titles[1]));
    await settle(tester);
    player.say(at(5));
    await settle(tester);
    expect(find.text('Боевой режим'), findsOneWidget);
    expect(find.textContaining('номер 1 о', findRichText: true), findsOneWidget);
    player.say(at(130));
    await settle(tester);
    expect(find.textContaining('номер 32 о', findRichText: true), findsOneWidget);
    await shoot(tester, 'combat_player');
    await tester.tap(find.textContaining('номер 33 о', findRichText: true));
    expect(player.seeks, [const Duration(seconds: 128)]);
    await tester.tap(button('Стенограмма на весь экран'));
    await settle(tester);
    await shoot(tester, 'combat_transcript');
    await tester.tap(button('Свернуть стенограмму'));
    await settle(tester);
    expect(button('Стенограмма на весь экран'), findsOneWidget);
  });

  for (final (name, size, edges) in const [
    ('Pixel 8', Size(412, 915), (52.0, 24.0)),
    ('iPhone 17 Pro Max', Size(440, 956), (62.0, 34.0)),
    ('невысокий Android', Size(384, 832), (32.0, 24.0)),
    ('с тремя кнопками внизу', Size(411, 891), (40.0, 48.0)),
  ]) {
    testWidgets('стенограмма помещается целиком: $name', (tester) async {
      services.settings.combatMode = true;
      await start(tester);
      tester.view
        ..devicePixelRatio = 3
        ..physicalSize = size * 3
        ..padding = FakeViewPadding(top: edges.$1 * 3, bottom: edges.$2 * 3)
        ..viewPadding = FakeViewPadding(top: edges.$1 * 3, bottom: edges.$2 * 3);
      await search(tester);
      await tester.tap(find.text(titles[1]));
      await settle(tester);
      player.say(at(5));
      await settle(tester);
      final strip = tester.getRect(find.byType(SpokenView));
      expect(strip.bottom, lessThanOrEqualTo(size.height - edges.$2));
      expect(strip.height, greaterThanOrEqualTo(150));
      await shoot(tester, 'fit_${size.width.round()}');
      // Надпись внизу уходит сама, её часы надо дождаться.
      await tester.pump(const Duration(seconds: 10));
    });
  }

  testWidgets('полный текст ролика открывается и копируется', (tester) async {
    await start(tester);
    await openSecond(tester);
    await press(tester, 'Текст видео');
    expect(find.text('Копировать всё'), findsOneWidget);
    expect(find.textContaining('номер 0 о'), findsOneWidget);
    await shoot(tester, 'transcript');
  });

  testWidgets('настройки плеера: скорость сразу уходит плееру', (tester) async {
    await start(tester);
    await openSecond(tester);
    await showControls(tester);
    await tester.tap(button('Настройки').last);
    await tester.pumpAndSettle();
    await shoot(tester, 'player_settings');
    await tester.tap(find.text('Скорость воспроизведения'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1,5×'));
    await tester.pumpAndSettle();
    expect((player.speeds.last, services.settings.speed), (1.5, 1.5));
  });

  testWidgets('горизонтально остаётся только видео, назад возвращает страницу', (tester) async {
    await start(tester);
    await openSecond(tester);
    player.say(at(130));
    tester.view.physicalSize = const Size(2340, 1080);
    await tester.pumpAndSettle();
    expect(find.byType(WatchDetails), findsNothing);
    await showControls(tester);
    expect(button('Выйти из полноэкранного режима'), findsWidgets);
    await shoot(tester, 'player_wide');
    await tester.tap(button('Далее').last);
    await tester.pumpAndSettle();
    expect(find.text(titles[0]), findsWidgets);
    await shoot(tester, 'up_next');
    tester.view.physicalSize = const Size(1080, 2340);
    await tester.pumpAndSettle();
    expect(find.byType(WatchDetails), findsOneWidget);
  });

  testWidgets('комментарии и подписки открываются без ошибок', (tester) async {
    await start(tester);
    for (final tab in ['Подписки', 'Главная']) {
      await tester.tap(find.text(tab).last);
      await settle(tester);
      await shoot(tester, 'tab_$tab');
    }
    await openSecond(tester);
    await tester.tap(find.text('Комментарии'));
    await settle(tester);
    await shoot(tester, 'comments');
    await tester.tap(button('Закрыть').last);
    await settle(tester);
    expect(find.text('Комментарии'), findsOneWidget);
  });

  testWidgets('свайп влево ставит в закачку, без места видно почему', (tester) async {
    services.settings.combatMode = true;
    await start(tester);
    device.free = 0;
    await tester.fling(find.text(titles[2]), const Offset(-500, 0), 1500);
    await tester.pumpAndSettle();
    expect(services.library.problems.keys, ['video000002']);
    await tester.tap(find.text('Скачанное'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Мало места'), findsWidgets);
    await shoot(tester, 'downloads');
    services.library.cancel('video000002');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('ссылка из другого приложения открывает один плеер', (tester) async {
    await start(tester);
    device.sharing
      ..add('Смотри https://youtu.be/video000001?si=x')
      ..add('https://youtu.be/video000003');
    await tester.pumpAndSettle();
    expect((player.opened.last, page.evaluate().length), ('video000003', 1));
  });

  testWidgets('окошко с видео разрешено, только пока видео играет', (tester) async {
    await start(tester);
    await openSecond(tester);
    const picture = (texture: 1, aspect: 1.5);
    player
      ..say(const PlayerState(videoId: 'video000001', isPlaying: true, picture: picture))
      ..say(const PlayerState(videoId: 'video000001', picture: picture));
    expect(device.allowed, [1.5, null]);
    device.floats.add(true);
    await tester.pump();
    expect(page, findsNothing);
    expect(find.byType(Texture), findsOneWidget);
    device.floats.add(false);
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
  });

  testWidgets('«Вы», настройки и сохранённое открываются', (tester) async {
    await start(tester);
    await tester.tap(find.text('Вы'));
    await tester.pumpAndSettle();
    expect(find.text('Вы не вошли в аккаунт'), findsOneWidget);
    await shoot(tester, 'you');
    for (final (row, text) in [('Сохранённое', 'Здесь пусто'), ('Очередь', 'Очередь пуста')]) {
      await tester.tap(find.text(row));
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget, reason: row);
      services.pages.back();
      await tester.pumpAndSettle();
    }
    await press(tester, 'Настройки');
    expect(find.text('Войти в аккаунт'), findsOneWidget);
    await shoot(tester, 'settings');
    final list = find.descendant(of: find.byType(SettingsScreen), matching: find.byType(Scrollable)).first;
    for (final title in ['Показывать Shorts', 'Показывать фильмы', 'Скрывать просмотренное']) {
      await tester.scrollUntilVisible(find.text(title), 100, scrollable: list);
    }
    await tester.scrollUntilVisible(find.text('Журнал'), 300, scrollable: list);
    expect(find.text('Счётчик кадров в плеере'), findsNothing, reason: 'служебное лежит в журнале');
    await tester.drag(list, const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Журнал'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Счётчик кадров в плеере'));
    await tester.pumpAndSettle();
    expect(services.settings.showsFrames, isTrue);
    services.pages.back();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Настройки AXR'), -200, scrollable: list);
    await tester.tap(find.text('Настройки AXR'));
    await tester.pumpAndSettle();
    expect(find.byType(AxrSettingsScreen), findsOneWidget, reason: 'настройки ведут к своим функциям');
  });

  testWidgets('новая версия видна на вкладке «AXR» и в настройках', (tester) async {
    await start(tester);
    final folder = temporaryFolder();
    services.update = AppUpdate(folder, MockClient((_) async => http.Response('', 404)), (_) async => null, (_) async {
      // Ставить в проверке нечего.
    }, services.memory)..release = (version: '9.9.9', size: 31000000, sha256: 'a' * 64, notes: ['Кнопка «Обновить»']);
    await tester.tap(find.text('AXR'));
    await tester.pumpAndSettle();
    expect(find.text('Вышла версия 9.9.9'), findsOneWidget);
    expect(find.text('Обновить, 31 МБ'), findsOneWidget);
    await shoot(tester, 'axr_update');
    services.pages.open(const SettingsScreen());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Обновить'), 200, scrollable: find.byType(Scrollable).last);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    await shoot(tester, 'settings_update');
    services.pages.back();
    await tester.pumpAndSettle();
    // На вкладке «AXR» место меряется по часам: уходим с неё.
    await tester.tap(find.text('Главная'));
    await tester.pumpAndSettle();
  });

  testWidgets('всё своё собрано на вкладке «AXR», она есть и в боевом режиме', (tester) async {
    await start(tester);
    expect(find.text('Shorts'), findsNothing);
    await tester.tap(find.text('AXR'));
    await tester.pumpAndSettle();
    await shoot(tester, 'axr');
    expect(find.text('RSS-ленты'), findsNothing);
    expect(find.text('Телевизор'), findsNothing);
    expect(find.text('Яркие эффекты'), findsNothing);
    await tester.tap(find.text('Настройки AXR'));
    await tester.pumpAndSettle();
    await shoot(tester, 'axr_settings');
    final list = find.descendant(of: find.byType(AxrSettingsScreen), matching: find.byType(Scrollable)).first;
    // Режим включают молнией, а виды выбирают в плеере: здесь этих строк нет.
    expect(find.textContaining('Осциллограф боевого'), findsNothing);
    expect(find.text('Вид стенограммы'), findsNothing);
    await tester.tap(find.text('Бегущая стенограмма'));
    await tester.pumpAndSettle();
    expect((services.settings.spokenTranscript, services.settings.combatMode), (false, false));
    services.settings.combatMode = true;
    await tester.pumpAndSettle();
    expect(find.byType(AxrSettingsScreen), findsOneWidget);
    await shoot(tester, 'axr_combat');
    await tester.pump(const Duration(seconds: 5));
    await tester.scrollUntilVisible(find.text('Яркие эффекты'), 300, scrollable: list);
    await tester.pumpAndSettle();
    await shoot(tester, 'axr_effects');
    expect(find.text('Показывать фильмы'), findsNothing, reason: 'лента настраивается в обычных настройках');
    await tester.scrollUntilVisible(find.text('SponsorBlock'), 200, scrollable: list);
    await tester.drag(list, const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SponsorBlock'));
    await tester.pumpAndSettle();
    expect(find.text('Просьба подписаться'), findsOneWidget);
    await shoot(tester, 'sponsors');
  });
}
