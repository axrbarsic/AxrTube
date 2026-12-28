import 'dart:io';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/web/web_address.dart';
import 'package:axrtube/web/web_memory.dart';
import 'package:axrtube/web/web_pane.dart';
import 'package:axrtube/web/web_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'shots.dart';
import 'torrents_test.dart' show PaperTorrents;

/// Окно без системы: страница — просто надпись.
class PaperPane extends WebPane {
  final asked = <String>[];

  @override
  Widget window() => Center(key: ValueKey(turn), child: Text('страница $url'));

  @override
  void go(String address, {bool resumes = false}) {
    asked.add('go $address');
    super.go(address, resumes: resumes);
  }

  @override
  void back() => asked.add('back');

  @override
  void rest({required bool isNeeded}) => asked.add('rest $isNeeded');
}

const _channel = 'axrtube/web/7';

Future<void> say(String what, [Object? about]) => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
    .handlePlatformMessage(_channel, const StandardMethodCodec().encodeMethodCall(MethodCall(what, about)), (_) {});

void main() {
  test('в строке адреса сайт отличается от слов', () {
    expect(WebAddress.from('  '), isNull);
    expect(WebAddress.from('archive.org'), 'https://archive.org');
    expect(WebAddress.from('archive.org/details/x y'), startsWith('https://www.google.com/search'));
    expect(WebAddress.from('http://old.site/a'), 'http://old.site/a');
    expect(WebAddress.from('10.0.0.5:8080'), 'https://10.0.0.5:8080');
    expect(WebAddress.from('фильм 1.5'), startsWith('https://www.google.com/search?q='));
    expect(WebAddress.from('версия2.0'), startsWith('https://www.google.com/search?q='));
    expect(WebAddress.site('https://www.archive.org/a'), 'archive.org');
  });

  testWidgets('на iPhone окно системное и новости ждут, пока экран их слушает', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final asked = <String>[], messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel(_channel), (call) async => asked.add(call.method));
    expect(hasBrowser, isTrue);
    final pane = PaperPane()..born(7);
    expect(asked, ['hear']);
    pane.dispose();
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async => null);
    final real = WebPane()..go('https://archive.org');
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: real.window()));
    expect(find.byType(UiKitView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    real.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  group('с папкой', () {
    late Directory folder;
    setUp(() => folder = temporaryFolder());
    tearDown(() => folder.deleteSync(recursive: true));

    test('закладки и последняя страница переживают перезапуск', () {
      final file = File('${folder.path}/m.json');
      WebMemory(SavedMap(file))
        ..mark('https://a.org/1', 'Первый')
        ..mark('https://a.org/1', 'Он же')
        ..unmark('https://archive.org/details/feature_films')
        ..last = (url: 'https://b.org', title: 'Б')
        ..asSite = true;
      final memory = WebMemory(SavedMap(file));
      expect(memory.marks, [(url: 'https://a.org/1', title: 'Первый')]);
      expect(memory.last?.title, 'Б');
      expect(memory.asSite, isTrue);
      memory.unmark('https://a.org/1');
      expect(WebMemory(SavedMap(file)).marks, isEmpty, reason: 'убранная закладка не возвращается');
    });

    testWidgets('сайт открывается, раздача с него уходит в плеер', (tester) async {
      await loadFonts();
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final torrents = PaperTorrents(), pane = PaperPane()..born(7);
      final services = Services(
        device: FakeDevice(folder)..free = 900 << 30,
        player: FakePlayer(),
        client: fakeTube,
        folder: folder,
      )..openShop(torrents);
      await tester.pumpWidget(AxrTubeApp(services: services));
      await tester.pumpAndSettle();
      services.pages.open(WebScreen(pane: pane));
      await tester.pumpAndSettle();
      expect(find.text('Internet Archive: фильмы'), findsOneWidget);
      await shoot(tester, 'web_start');

      await tester.tap(find.byType(TextField).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'archive.org');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();
      expect(pane.asked, contains('go https://archive.org'));
      await say('page', {'url': 'https://archive.org/', 'title': 'Архив', 'back': false, 'forward': false});
      await say('finished');
      await tester.pumpAndSettle();
      expect(find.text('страница https://archive.org/'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.star_border));
      await tester.pumpAndSettle();
      await shoot(tester, 'web_page');

      await say('trouble', 'Сайт не отвечает');
      await tester.pumpAndSettle();
      expect(find.text('Попробовать ещё раз'), findsOneWidget);
      await tester.tap(find.text('Попробовать ещё раз'));
      await tester.pump();
      expect(pane.asked.last, 'go https://archive.org/');

      await say('page', {'url': 'https://archive.org/b', 'title': 'Б', 'back': true, 'forward': false});
      await say('finished');
      services.pages.back();
      await tester.pumpAndSettle();
      expect(pane.asked.last, 'back', reason: 'кнопка «назад» листает страницы сайта');

      await say('torrent', Uint8List.fromList([100, 101]));
      await tester.pumpAndSettle();
      expect(torrents.added, [100, 101]);
      expect(find.text('Смотреть: серия 1'), findsOneWidget);
      expect(pane.asked.last, 'rest true');

      services.pages.back();
      await tester.pumpAndSettle();
      expect(find.text('страница https://archive.org/b'), findsOneWidget, reason: 'вернулись на ту же страницу');
      await say('page', {'url': 'https://archive.org/', 'title': 'Архив', 'back': false, 'forward': false});
      services.pages.back();
      await tester.pumpAndSettle();
      expect(find.text('Продолжить'), findsOneWidget);
      services.pages.back();
      await tester.pumpAndSettle();
      expect(find.byType(WebScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
