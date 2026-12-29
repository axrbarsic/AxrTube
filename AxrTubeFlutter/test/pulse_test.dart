import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/axr/axr_tab.dart';
import 'package:axrtube/core/json.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/player/playback_view.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/player/receiver.dart';
import 'package:axrtube/storage/room_use.dart';
import 'package:axrtube/torrents/film_pulse.dart';
import 'package:axrtube/torrents/piece_map.dart';
import 'package:axrtube/torrents/pulse_panel.dart';
import 'package:axrtube/torrents/pulse_watch.dart';
import 'package:axrtube/torrents/pulse_words.dart';
import 'package:axrtube/torrents/torrent.dart';
import 'package:axrtube/torrents/torrents.dart';
import 'package:axrtube/tv/air.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'shots.dart';

/// Каждому файлу свой номер, как в жизни.
class SharpDevice extends FakeDevice {
  SharpDevice(super.folder);

  @override
  Future<String> sha256(String text) async => text.codeUnits
      .fold(7, (sum, unit) => (sum * 31 + unit) & 0xffffffffffff)
      .toRadixString(16)
      .padLeft(64, '0')
      .split('')
      .reversed
      .join();
}

class PulseTorrents extends Torrents {
  final torrent = Torrent('20ad823c0cc00c18ca08744f121e4daa49633e69', 'Pioneer One', [
    for (var index = 0; index < 30; index++)
      (index: index, name: 'Pioneer.One.S01E${'${index + 1}'.padLeft(2, '0')}.mkv', folder: '', size: 147 * (8 << 20)),
  ])..isLive = true;
  FilmPulse now = const FilmPulse();
  int asked = 0, sweeps = 0;

  @override
  bool get canStream => true;
  @override
  List<Torrent> get all => [torrent];
  @override
  Future<void> start() async {}
  @override
  Future<Torrent> add(List<int> what) async => torrent;
  @override
  Future<void> choose(Torrent torrent, Set<int> files) async {}
  @override
  Future<void> resume(Torrent torrent) async {}
  @override
  Future<void> pause(Torrent torrent) async {}
  @override
  Future<void> remove(Torrent torrent, {required bool withFiles}) async {}
  @override
  Future<void> sweep() async => sweeps++;
  @override
  Future<FilmPulse?> pulse(String torrent, int file) async {
    asked++;
    return now;
  }
}

FilmPulse told({int got = 0, int reading = 70, Map<String, double> loading = const {}, int from = 0, int to = 0}) =>
    const FilmPulse(size: 147 * (8 << 20), part: 0.2).told(
      Json({
        'got': got,
        'peers': 3,
        'tries': 5,
        'piece': 8 << 20,
        'have': [for (var index = 0; index < 147; index++) index >= from && index < to ? '1' : '0'].join(),
        'loading': loading,
        'reading': reading,
      }),
    );

void main() {
  test('слова говорят, чего именно ждём', () {
    String say(FilmPulse? pulse, {bool isWaiting = true, double speed = 0}) =>
        PulseWords.now(pulse, isWaiting: isWaiting, speed: speed, supply: const Duration(seconds: 90));
    expect(say(null), 'Спрашиваю движок…');
    expect(say(const FilmPulse()), 'Ищу раздающих');
    expect(say(const FilmPulse(tries: 7)), 'Дозваниваюсь до раздающих: 7');
    expect(say(told()), 'Жду очереди у раздающего');
    expect(say(told(loading: {'70': 0.5})), 'Качаю кусок: 4,2 МБ из 8,4 МБ');
    expect(say(told(from: 70, to: 75)), 'Открываю картинку');
    expect(say(told(from: 70, to: 75), isWaiting: false), 'Можно смотреть, запас есть');
    expect(say(told(from: 70, to: 75), isWaiting: false, speed: 9), 'Можно смотреть, качаю наперёд');
    expect(say(told(from: 70, to: 147), isWaiting: false), 'Скачано до самого конца');
  });

  test('запас считается от места плеера до первой дыры', () {
    expect(told(from: 60, to: 75).ahead, 5 * (8 << 20));
    expect(told(from: 0, to: 60).ahead, 0);
    expect(told(from: 0, to: 60).wanted?.index, 70);
  });

  test('рассказ о раздаче помещается в посылку Bluetooth и читается обратно', () {
    final big = const FilmPulse(size: 9, part: 0.5).told(
      Json({
        'piece': 4,
        'have': [for (var i = 0; i < 6000; i++) i % 7 == 0 ? '0' : '1'].join(),
        'reading': 3,
      }),
    );
    final sent = jsonEncode(big.toMap(speed: 5));
    expect(Parcel.wrap(sent).length, lessThan(1000));
    final again = FilmPulse.read(jsonDecode(sent))!;
    expect(again.have, big.have);
    expect((again.reading, again.speed, again.got), (3, 5.0, null));
    expect(FilmPulse.read({'peers': 1}), isNull);
  });

  test('тысячи мелких кусков складываются в клетки, пальцем попадаем в нужную', () {
    final pulse = const FilmPulse().told(
      Json({
        'have': '1' * 2000 + '0' * 2000,
        'loading': {'3999': 0.5},
      }),
    );
    final cells = PieceGrid.cells(pulse, const {});
    expect(cells.length, PieceGrid.most);
    expect((cells.first.part, cells[79].part, cells[80].part), (1, 1, 0));
    expect(cells.last.isLoading, isTrue);
    final grid = PieceGrid(cells.length, 360);
    for (final index in [0, 21, 22, 100, 159]) {
      expect(grid.under(grid.at(index).center), index);
    }
    expect(grid.under(const Offset(9999, 9999)), 159);
  });

  test('место делится на понятные части', () {
    final parts = RoomUse.split(total: 1000, films: 500, chosen: 200, saved: 100, streams: 50, pictures: 20);
    expect(parts[RoomPart.films], 200);
    expect(parts[RoomPart.supply], 300);
    expect(parts[RoomPart.rest], 330);
    final phone = RoomUse.split(total: 0, films: 500, chosen: null, saved: 0, streams: 0, pictures: 0);
    expect((phone[RoomPart.films], phone[RoomPart.supply], phone[RoomPart.rest]), (500, 0, 0));
  });

  group('на экране', () {
    late Directory folder;
    late FakeDevice device;
    late FakePlayer player;
    late PulseTorrents torrents;
    late Services services;
    setUpAll(loadFonts);
    setUp(() {
      folder = temporaryFolder();
      (device, player, torrents) = (SharpDevice(folder)..free = 21 << 30, FakePlayer(), PulseTorrents());
      services = Services(device: device, player: player, client: fakeTube, folder: folder)..openShop(torrents);
    });
    tearDown(() => folder.deleteSync(recursive: true));

    Future<void> start(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1290, 2796);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(AxrTubeApp(services: services));
      await tester.pumpAndSettle();
    }

    testWidgets('под фильмом живая карта, нажатие на клетку перематывает', (tester) async {
      await start(tester);
      torrents.now = told(got: 5 << 20, from: 0, to: 20, loading: {'70': 0.4, '71': 0.1});
      unawaited(services.films!.play(torrents.torrent, torrents.torrent.films[2]));
      await tester.pump(const Duration(milliseconds: 400));
      final id = services.playback.current!.id;
      player.say(PlayerState(videoId: id, isLoading: true, duration: const Duration(minutes: 49)));
      await tester.pump(const Duration(milliseconds: 600));
      torrents.now = told(got: 6 << 20, from: 0, to: 20, loading: {'70': 0.6, '71': 0.2});
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Качаю кусок: 5,0 МБ из 8,4 МБ'), findsOneWidget);
      expect(find.textContaining('3 раздающих'), findsOneWidget, reason: 'и поверх видео');
      expect(services.pulse!.speed, greaterThan(500000));
      await shoot(tester, 'pulse', isWaiting: true);

      final map = tester.getRect(find.byType(PieceMap)), grid = PieceGrid(147, map.width);
      final height = tester.getSize(find.byType(PulsePanel)).height;
      // Палец на карте меняет подсказку, но панель от этого не прыгает.
      final finger = await tester.startGesture(map.topLeft + grid.at(49).center);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSize(find.byType(PulsePanel)).height, height);
      await finger.up();
      expect(player.seeks.last.inSeconds, closeTo(services.playback.length.inSeconds / 3, 1));

      torrents.now = told(got: 60 << 20, from: 49, to: 90, reading: 50, loading: {'90': 0.7, '91': 0.3});
      player.say(PlayerState(videoId: id, isPlaying: true, duration: const Duration(minutes: 49)));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('13 мин'), findsOneWidget);
      expect(tester.getSize(find.byType(PulsePanel)).height, height, reason: 'слова сменились, а место то же');
      await shoot(tester, 'pulse-play');

      // Ниже — соседние серии, и другая включается прямо отсюда.
      await tester.drag(find.text('Можно смотреть, качаю наперёд'), const Offset(0, -420));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Серия 2'), findsOneWidget);
      expect(find.text('Серия 1'), findsNothing);
      await shoot(tester, 'pulse-series');
      await tester.tap(find.text('Серия 4'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(services.playback.current!.title, contains('S01E04'));

      // Плеер закрыли: спрашивать движок больше незачем.
      await services.playback.close();
      await tester.pump(const Duration(seconds: 1));
      final asked = torrents.asked;
      await tester.pump(const Duration(seconds: 3));
      expect(torrents.asked, asked);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('фильм идёт на телевизоре: панель та же, данные его, а полоса не врёт', (tester) async {
      // Часы проверки, а не настоящие: между ответами телевизора проходит полторы секунды.
      services.pulse = PulseWatch(torrents, services.playback, services.cinema, now: tester.binding.clock.now);
      await start(tester);
      unawaited(services.films!.play(torrents.torrent, torrents.torrent.films[2]));
      await tester.pump(const Duration(milliseconds: 400));
      final id = services.playback.current!.id, asked = <int>[];
      FilmPulse? far = told(from: 70, to: 90, reading: 72, loading: {'90': 0.5});
      services.pulse!
        ..isFarFilm = ((_) => true)
        ..askFar = () async {
          asked.add(1);
          // Туда и обратно тем же путём, что и между устройствами.
          return FilmPulse.read(jsonDecode(jsonEncode(far?.toMap(speed: 3000000))));
        };
      player.say(
        PlayerState(
          videoId: id,
          isPlaying: true,
          position: const Duration(minutes: 24),
          buffered: const Duration(minutes: 25),
          duration: const Duration(minutes: 49),
          receiver: const Receiver(ReceiverStage.playing, '', isApp: true),
        ),
      );
      final own = torrents.asked;
      for (var step = 0; step < 12; step++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Можно смотреть, качаю наперёд'), findsOneWidget);
      expect(find.text('раздающих'), findsOneWidget);
      expect(find.byType(PieceMap), findsOneWidget);
      expect(torrents.asked, own, reason: 'движок телефона тут ни при чём');
      expect(asked.length, lessThan(6), reason: 'Bluetooth не забиваем');
      expect(services.playback.isFullyLoaded, isFalse);
      expect(services.playback.needsNetwork, isFalse);
      await shoot(tester, 'pulse-tv');
      far = null;
      for (var step = 0; step < 14; step++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Спрашиваю телевизор…'), findsOneWidget);
      await services.playback.close();
      await tester.pumpWidget(const SizedBox());
    });

    /// Кэш роликов держит служба плеера.
    void keepStreams(WidgetTester tester, int size) {
      const channel = MethodChannel('axrtube/streams');
      final mock = tester.binding.defaultBinaryMessenger;
      mock.setMockMethodCallHandler(channel, (call) async => call.method == 'size' ? size : null);
      addTearDown(() => mock.setMockMethodCallHandler(channel, null));
    }

    testWidgets('на вкладке «AXR» видно, сколько места занято', (tester) async {
      keepStreams(tester, 640000000);
      device.disk = (total: 4200000000, films: 2900000000);
      torrents.torrent
        ..wanted = {0}
        ..done = [1200000000];
      await start(tester);
      await tester.tap(find.text('AXR').last);
      await tester.pumpAndSettle();
      await shoot(tester, 'axr_films');
      final list = find.descendant(of: find.byType(AxrTab), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('Запас просмотра фильмов'), 400, scrollable: list);
      await tester.pumpAndSettle();
      expect(find.text('AxrTube занял 4,2 ГБ'), findsOneWidget);
      expect(find.text('Запас просмотра фильмов'), findsOneWidget);
      await shoot(tester, 'room');
      await tester.tap(find.text('AxrTube занял 4,2 ГБ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Стереть запас просмотра фильмов'));
      expect(torrents.sweeps, 1);
      await shoot(tester, 'storage');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
