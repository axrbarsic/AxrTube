import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/journal/journal.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/sense/frame_sense.dart';
import 'package:axrtube/sense/facts.dart';
import 'package:axrtube/sense/playback_sense.dart';
import 'package:axrtube/sense/promise.dart';
import 'package:axrtube/sense/screen_sense.dart';
import 'package:axrtube/sense/touch_sense.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:axrtube/youtube/player_info.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// Ломаем нарочно и смотрим, заметит ли приложение само.
void main() {
  late Directory folder;
  var now = DateTime(2026, 12, 25, 10);
  setUp(() {
    folder = temporaryFolder();
    now = DateTime(2026, 12, 25, 10);
    Journal.shared = Journal(Directory('${folder.path}/journal'));
  });
  tearDown(() {
    Journal.shared = null;
    folder.deleteSync(recursive: true);
  });
  List<String> errors() => [for (final record in Journal.shared!.problems()) record.text];

  test('обещание: о поломке говорит один раз, потом о её конце', () {
    final promise = Promise('звук', const Duration(seconds: 4));
    Outcome? at(int second, {required bool isKept}) =>
        promise.check(now.add(Duration(seconds: second)), isKept: isKept);
    expect([at(0, isKept: false), at(3, isKept: false)], [null, null]);
    expect(at(4, isKept: false), isA<Broken>());
    expect(at(9, isKept: false), isNull);
    expect((at(10, isKept: true)! as Restored).after, const Duration(seconds: 10));
    expect(at(11, isKept: true), isNull);
  });

  test('нормы: своё обычное время запоминается, долгое и частые отказы замечаются', () {
    final file = File('${folder.path}/norms.json'), facts = Facts(SavedMap(file));
    for (var time = 0; time < 8; time++) {
      facts.took('пуск', Duration(milliseconds: 700 + time * 10));
    }
    facts.took('пуск', const Duration(milliseconds: 1500));
    expect(errors(), isEmpty, reason: 'разницу меньше полутора секунд человек не заметит');
    Facts(SavedMap(file)).took('пуск', const Duration(seconds: 6));
    expect(errors().single, startsWith('[norm] пуск: намного дольше обычного'));
    for (var time = 0; time < 5; time++) {
      facts.failed('лента');
    }
    expect(errors().first, '[norm] лента: отказ 3 раза подряд');
    expect(errors(), hasLength(2));
  });

  test('замер, который прервал сон телефона, не считается', () {
    final facts = Facts(SavedMap(File('${folder.path}/norms.json'))), done = facts.begin('пуск');
    facts.sleep();
    done(isFine: true);
    expect(File('${folder.path}/norms.json').existsSync(), isFalse);
  });

  group('экран', () {
    late ScreenSense sense;
    setUp(() => sense = ScreenSense());

    Future<List<String>> after(WidgetTester tester, Widget screen, {int seconds = 30}) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
      for (var second = 0; second <= seconds; second += 3) {
        await tester.pump(const Duration(milliseconds: 50));
        sense.judge(ScreenSense.look()!, now.add(Duration(seconds: second)));
      }
      return [...errors()];
    }

    testWidgets('исправный экран молчит', (tester) async {
      const words = Column(
        children: [SizedBox(height: 300), Text('Ночной джаз'), Text('Three days ago in Paris'), Text('6 дней назад')],
      );
      expect(await after(tester, words), isEmpty);
    });

    testWidgets('загрузка, которая не кончается', (tester) async {
      const screen = Center(child: CircularProgressIndicator());
      expect(await after(tester, screen, seconds: 9), isEmpty);
      expect((await after(tester, screen)).single, contains('загрузка крутится'));
    });

    testWidgets('английские надписи и техническая запись', (tester) async {
      const screen = Column(
        children: [
          SizedBox(height: 300),
          Text('1 day ago'),
          Text('Instance of \'Video\''),
          Text('Join this channel to get access'),
        ],
      );
      final found = await after(tester, screen);
      expect(found.where((text) => text.contains('осталась английской')), hasLength(2));
      expect(found.where((text) => text.contains('техническая запись')), hasLength(1));
    });

    testWidgets('пустота, а спрятанное не считается', (tester) async {
      expect(
        (await after(tester, const Offstage(child: Text('1 day ago')))).single,
        contains('посередине экрана пусто'),
      );
    });

    testWidgets('содержимое не помещается', (tester) async {
      // В тестах Flutter сам бросает ошибку, в готовой сборке он молчит.
      final before = FlutterError.onError;
      FlutterError.onError = (_) {};
      const row = SizedBox(
        width: 100,
        child: Row(children: [SizedBox(width: 160, height: 20, child: Text('Кнопка'))]),
      );
      final found = await after(tester, const Column(children: [SizedBox(height: 300), row]));
      FlutterError.onError = before;
      expect(found.single, allOf(contains('не помещается'), contains('60 точек'), contains('Кнопка')));
    });
  });

  testWidgets('кнопка, которая не отвечает, замечена со второго нажатия', (tester) async {
    final touch = TouchSense()..start();
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                TextButton(onPressed: () {}, child: const Text('Мёртвая')),
                TextButton(onPressed: () => setState(() => count++), child: Text(count.isEven ? 'Живая' : 'Нажата')),
                TextButton(onPressed: TouchSense.acted, child: const Text('Молча работает')),
              ],
            ),
          ),
        ),
      ),
    );
    Future<void> press(String label) async {
      await tester.tap(find.text(label));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 2));
    }

    await press('Живая');
    await press('Нажата');
    await press('Молча работает');
    await press('Молча работает');
    await press('Мёртвая');
    expect(touch.told, isEmpty);
    await press('Мёртвая');
    expect(touch.told.single, contains('«Мёртвая»'));
    touch.stop();
  });

  group('плеер', () {
    late FakePlayer player;
    late Playback playback;
    late PlaybackSense sense;
    late List<String> broken;
    var isRefused = false;
    setUp(() {
      isRefused = false;
      final memory = SavedMap(File('${folder.path}/settings.json'));
      player = FakePlayer();
      playback = Playback(
        player: player,
        settings: Settings(memory),
        resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async => isRefused
            ? throw const Unavailable('Playback is blocked today')
            : PlayableSource(
                info: PlayerInfo(
                  videoId: id,
                  title: '',
                  channel: '',
                  duration: const Duration(minutes: 3),
                  isLive: false,
                  hls: null,
                  formats: const [],
                ),
                url: Uri.parse('https://example.com/$id'),
                agent: '',
                isHls: true,
              ),
        saved: (_) => null,
        sponsorsOf: (_, _) async => const [],
        memory: memory,
        pageOf: (_) async => const WatchPage(),
      );
      broken = [];
      sense = PlaybackSense(playback)..onBroken = broken.add;
    });
    tearDown(() {
      sense.dispose();
      playback.dispose();
    });

    void live(int seconds, {bool isMoving = true, bool hasPicture = true, bool? isShown, String id = 'a'}) {
      for (var second = 0; second < seconds; second++) {
        now = now.add(const Duration(seconds: 1));
        player.say(
          PlayerState(
            videoId: id,
            isPlaying: true,
            position: Duration(seconds: isMoving ? now.second + now.minute * 60 : 7),
            isShown: isShown,
            picture: hasPicture ? (texture: 1, aspect: 1.7) : null,
          ),
        );
        sense.check(now);
      }
    }

    test('исправный пуск замеряется, молчание и чёрный экран замечаются', () async {
      Facts.shared = Facts(SavedMap(File('${folder.path}/norms.json')));
      addTearDown(() => Facts.shared = null);
      await playback.open(video('a'));
      live(20);
      expect(broken, isEmpty);
      expect(SavedMap(File('${folder.path}/norms.json'))['пуск'], hasLength(1));
      live(12, hasPicture: false);
      expect(broken, ['звук идёт, а картинки нет']);
      live(3);
      live(12, isShown: false);
      expect(broken, hasLength(2), reason: 'плеер знает размер кадра, но на экране чёрное');
      live(8, isMoving: false);
      expect(broken.last, 'звук не идёт, хотя должен');
    });

    test('играет чужой ролик, отказ показан по-английски', () async {
      await playback.open(video('a'));
      live(8, id: 'b');
      expect(broken, ['плеер играет не тот ролик, что на экране']);
      isRefused = true;
      await playback.open(video('c'));
      expect(broken.last, 'причина отказа показана не по-русски');
    });

    test('сон телефона поломкой не считается', () async {
      await playback.open(video('a'));
      live(3, isMoving: false);
      now = now.add(const Duration(hours: 5));
      live(3, isMoving: false);
      expect(broken, isEmpty);
    });
  });

  testWidgets('надписи и кнопки за рамками замечены, прокрутка вбок и длинные названия — нет', (tester) async {
    Future<List<String>> look(Widget child) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
      final found = [for (final oddity in ScreenSense.look()!.oddities) oddity.what];
      return found.where((what) => !what.contains('пусто')).toList();
    }

    Widget at(double left, Widget child) => Stack(
      children: [Positioned(left: left, top: 200, child: child)],
    );
    final wide = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(await look(at(20, const Text('На месте'))), isEmpty);
    expect(
      await look(at(wide - 30, const Text('Наполовину за краем', softWrap: false))),
      contains('надпись ушла за край экрана'),
    );
    expect(
      await look(
        at(
          wide - 30,
          GestureDetector(
            onTap: () {},
            child: Container(width: 80, height: 40, color: Colors.red),
          ),
        ),
      ),
      contains('кнопка ушла за край экрана'),
    );
    expect(
      await look(
        at(
          20,
          const SizedBox(width: 60, child: Text('Короткая подпись', maxLines: 1, overflow: TextOverflow.ellipsis)),
        ),
      ),
      contains('короткая надпись обрезана'),
    );
    expect(
      await look(at(20, const SizedBox(width: 200, height: 9, child: Text('Срезана снизу')))),
      contains('надпись не помещается по высоте'),
    );
    expect(
      await look(
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [for (var i = 0; i < 30; i++) Text('Плашка номер $i  ')],
          ),
        ),
      ),
      isEmpty,
    );
    expect(
      await look(
        const SizedBox(width: 200, child: Text('Очень длинное название ролика, которое обрезают', maxLines: 1)),
      ),
      isEmpty,
    );
  });

  group('плавность интерфейса', () {
    var at = 0;
    String? run(FrameSense sense, List<int> gaps, DateTime now) {
      String? news;
      for (var i = 0; i < 180; i++) {
        at += gaps[i % gaps.length];
        news = sense.add(at: at, cost: (wait: 1000, build: 2000, raster: 5000), now: now) ?? news;
      }
      return news;
    }

    test('частота экрана пишется один раз, рывки — не чаще раза в минуту', () {
      final sense = FrameSense(), now = DateTime(2026);
      sense.add(at: at, cost: (wait: 0, build: 0, raster: 0), now: now);
      expect(
        run(sense, [8333], now),
        'экран 120 Гц, интерфейс 120 к/с: ожидание 1.0 мс, сборка 2.0 мс, отрисовка 5.0 мс',
      );
      expect(run(sense, [8333], now), isNull);
      expect(run(sense, [8333, 16667], now), isNull);
      expect(
        run(sense, [8333, 16667], now.add(const Duration(minutes: 2))),
        startsWith('экран 120 Гц, интерфейс 80 к/с'),
      );
      expect(run(sense, [16667], now), startsWith('экран 60 Гц, интерфейс 60 к/с'));
    });

    test('покой между движениями рывком не считается', () {
      final sense = FrameSense(), now = DateTime(2026);
      expect(run(sense, [200000], now), isNull);
    });
  });
}
