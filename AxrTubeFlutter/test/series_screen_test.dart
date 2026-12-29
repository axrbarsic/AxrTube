import 'dart:io';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/torrents/films_screen.dart';
import 'package:axrtube/torrents/torrent.dart';
import 'package:axrtube/torrents/torrents.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'shots.dart';

/// Раздача на сто серий: четыре сезона по двадцать пять.
class LongTorrents extends Torrents {
  final asked = <String>[];
  final torrent = Torrent('08ada5a7a6183aae1e09d831df6748d566095a10', 'Большой сериал (сезоны 1–4) WEB-DL 1080p', [
    for (var index = 0; index < 100; index++)
      (
        index: index,
        name: 'S0${index ~/ 25 + 1}E${'${index % 25 + 1}'.padLeft(2, '0')}.Название серии ${index + 1}.1080p.mkv',
        folder: 'Сезон ${index ~/ 25 + 1}',
        size: 1500 << 20,
      ),
  ]);

  @override
  List<Torrent> get all => [torrent];
  @override
  Future<void> start() async {}
  @override
  Future<Torrent> add(List<int> what) async => torrent;
  @override
  Future<void> choose(Torrent torrent, Set<int> files) async => asked.add('choose ${files.length}');
  @override
  Future<void> resume(Torrent torrent) async => torrent.isLive = true;
  @override
  Future<void> pause(Torrent torrent) async {}
  @override
  Future<void> remove(Torrent torrent, {required bool withFiles}) async {}
}

void main() {
  late Directory folder;
  late FakeDevice device;
  late LongTorrents torrents;
  late Services services;
  setUpAll(loadFonts);
  setUp(() {
    folder = temporaryFolder();
    (device, torrents) = (FakeDevice(folder)..free = 900 << 30, LongTorrents());
    services = Services(device: device, player: FakePlayer(), client: fakeTube, folder: folder)..openShop(torrents);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AxrTubeApp(services: services));
    await tester.pumpAndSettle();
    await services.films!.take('magnet:?xt=urn:btih:08ada5a7a6183aae1e09d831df6748d566095a10');
    await tester.pumpAndSettle();
  }

  testWidgets('раздача на сто серий сначала даёт выбрать', (tester) async {
    torrents.torrent
      ..done = [1500 << 20, 700 << 20]
      ..wanted = {0, 1};
    await start(tester);
    expect(torrents.asked, isEmpty, reason: 'само ничего не качается');
    expect(services.playback.current, isNull);
    expect(find.text('Смотреть: сезон 1, серия 1'), findsOneWidget);
    expect(find.text('25 серий · скачано 1 · качается 1'), findsOneWidget);
    await shoot(tester, 'series');

    await tester.tap(find.text('Сезон 3'));
    await tester.pumpAndSettle();
    expect(find.text('Название серии 51'), findsOneWidget);
    await tester.tap(find.textContaining('Скачать все'));
    await tester.pumpAndSettle();
    expect(torrents.asked, ['choose 27']);
    expect(find.text('25 серий · качается 25'), findsOneWidget);
    await tester.tap(find.text('Остановить'));
    await tester.pumpAndSettle();
    expect(torrents.torrent.wanted, {0, 1});
  });

  testWidgets('над торрентами видно, включён ли VPN, и сторожа можно отпустить', (tester) async {
    torrents.torrent.problem = 'Жду VPN';
    await start(tester);
    services.pages.open(const FilmsScreen());
    await tester.pumpAndSettle();
    expect(find.text('VPN выключен, торренты стоят'), findsOneWidget);
    await shoot(tester, 'films');
    device.vpn = 'utun9';
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('VPN включён, провайдер торрентов не видит'), findsOneWidget);
    device.vpn = null;
    await tester.tap(find.text('Торренты только через VPN'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(services.settings.torrentsNeedVpn, isFalse);
    expect(find.text('VPN выключен, провайдер видит торренты'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('серия ищется по названию и открывается, за ней стоят остальные', (tester) async {
    await start(tester);
    await tester.enterText(find.byType(TextField).last, 'серии 77');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Название серии 77'));
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
    expect(services.playback.current?.title, contains('S04E02'));
    expect(services.playback.queue.videos, hasLength(24));
    expect(torrents.torrent.wanted, {76});
    expect(tester.takeException(), isNull);
  });
}
