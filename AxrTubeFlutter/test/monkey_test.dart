import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/channel/channel.dart';
import 'package:axrtube/home/home_shell.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/sense/screen_sense.dart';
import 'package:axrtube/sense/touch_sense.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';

/// Тычет приложение наугад, а сеть в это время ломается как попало. Правильных ответов здесь нет: проверяется то,
/// что верно всегда. Порядок задаёт номер, поэтому найденный сбой повторяется.
/// Больше прогонов: `AXR_CHAOS=<первый номер>:<сколько>`.
class Monkey {
  Monkey(this.tester, int seed) : dice = Random(seed), hasAccount = seed.isEven;

  final WidgetTester tester;
  final Random dice;

  /// Каждый второй раз человек вошёл в аккаунт: тогда живы оценки и подписки.
  final bool hasAccount;

  /// Что на самом деле записано на YouTube: оценка ролика и подписка на канал.
  final rated = <String, Rating>{}, follows = <String, bool>{};
  final story = <String>[];
  final folder = temporaryFolder();
  late final player = FakePlayer(), device = FakeDevice(folder);
  late final Services services = Services(device: device, player: player, client: MockClient(_answer), folder: folder);

  /// Как сейчас ведёт себя сеть.
  String weather = 'исправна';
  int second = 0;

  Future<http.Response> _answer(http.Request request) async {
    final bad = weather == 'как попало' && dice.nextBool();
    if (request.url.host == 'oauth2.googleapis.com') return http.Response('{"access_token":"a"}', 200);
    if (weather == 'пропала' || bad && dice.nextBool()) throw const SocketException('обрыв');
    if (weather == 'медленная') await Future<void>.delayed(Duration(milliseconds: 200 + dice.nextInt(4000)));
    if (bad) return http.Response('{}', const [200, 400, 429, 500][dice.nextInt(4)]);
    if (_write(request)) return http.Response('{}', 200);
    final copy = http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..bodyBytes = request.bodyBytes;
    return http.Response.fromStream(await fakeTube.send(copy));
  }

  bool _write(http.Request request) {
    final deed = request.url.path.split('/v1/').last;
    if (!deed.startsWith('like/') && !deed.startsWith('subscription/')) return false;
    final body = jsonDecode(request.body) as Map<String, Object?>;
    if (deed.startsWith('subscription/')) {
      follows[(body['channelIds']! as List<Object?>).single! as String] = deed.endsWith('/subscribe');
    } else {
      rated[(body['target']! as Map<String, Object?>)['videoId']! as String] = switch (deed) {
        'like/like' => Rating.like,
        'like/dislike' => Rating.dislike,
        _ => Rating.none,
      };
    }
    return true;
  }

  Future<void> start() async {
    // Маленький, обычный и большой телефон; шрифт в системе бывает и крупным.
    tester.view.physicalSize = const [Size(1125, 2001), Size(1080, 2340), Size(1320, 2868)][dice.nextInt(3)];
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = const [1.0, 1.0, 1.15, 1.3][dice.nextInt(4)];
    story.add('экран ${tester.view.physicalSize / 3}, шрифт ×${tester.platformDispatcher.textScaleFactor}');
    services.settings.combatMode = dice.nextInt(4) == 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('axrtube/streams'),
      (call) async => call.method == 'size' ? 0 : null,
    );
    if (hasAccount) {
      device.secrets['refresh'] = 'мой';
      await services.account.restore();
    }
    await tester.pumpWidget(AxrTubeApp(services: services));
    await rest();
  }

  Future<void> rest([int seconds = 1]) async {
    for (var step = 0; step < seconds * 4; step++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  /// Всё, на что сейчас можно нажать, не считая вылезшего за край экрана.
  List<Offset> _buttons() {
    final found = <Offset>[], screen = Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
    void visit(Element element) {
      if (element.renderObject case final RenderBox box
          when element is RenderObjectElement && box.attached && box.hasSize && TouchSense.canPress(box)) {
        final place = box.localToGlobal(box.size.center(Offset.zero));
        if (screen.deflate(4).contains(place)) found.add(place);
      }
      element.debugVisitOnstageChildren(visit);
    }

    WidgetsBinding.instance.rootElement!.debugVisitOnstageChildren(visit);
    return found;
  }

  Future<void> act() async {
    switch (dice.nextInt(20)) {
      case < 10:
        final buttons = _buttons();
        if (buttons.isEmpty) return;
        final place = buttons[dice.nextInt(buttons.length)];
        story.add('нажать ${place.dx.round()},${place.dy.round()} на ${ScreenSense.look()?.title}');
        await tester.tapAt(place);
      case < 13:
        final way = Offset(0, dice.nextBool() ? -400 : 300);
        story.add('листать ${way.dy}');
        await tester.flingFrom(const Offset(200, 500), way, 1200);
      case 13:
        final way = Offset(dice.nextBool() ? -250 : 250, 0);
        story.add('смахнуть ${way.dx}');
        await tester.flingFrom(const Offset(210, 450), way, 1200);
      case 14:
        story.add('назад');
        await tester.binding.handlePopRoute();
      case 15:
        weather = const ['исправна', 'пропала', 'медленная', 'как попало'][dice.nextInt(4)];
        story.add('сеть $weather');
      case 16:
        story.add('свернуть и вернуться');
        for (final state in const [
          AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, //
          AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
      default:
        if (player.opened.lastOrNull case final id? when services.playback.current != null) {
          final isEnded = dice.nextInt(6) == 0, hasFailed = !isEnded && dice.nextInt(6) == 0;
          story.add(
            isEnded
                ? 'ролик кончился'
                : hasFailed
                ? 'плеер отказал'
                : 'ролик играет',
          );
          _play(id, isEnded: isEnded, hasFailed: hasFailed);
        }
    }
  }

  void _play(String id, {bool isEnded = false, bool hasFailed = false}) => player.say(
    PlayerState(
      videoId: id,
      isPlaying: !isEnded && !hasFailed,
      isEnded: isEnded,
      position: Duration(seconds: second += 7),
      duration: const Duration(minutes: 10),
      picture: services.playback.withPicture ? (texture: 1, aspect: 1.7) : null,
      error: hasFailed ? 'Не удалось подключиться к серверу.' : null,
    ),
  );

  /// Сеть починилась — и всё незаконченное обязано кончиться само или показать причину.
  Future<void> judge() async {
    weather = 'исправна';
    await rest(6);
    if (player.opened.lastOrNull case final id? when services.playback.current?.id == id) _play(id);
    for (final MapEntry(key: id, value: rating) in rated.entries) {
      expect(services.opinions.of(id), rating, reason: 'оценка ролика $id');
    }
    for (final MapEntry(key: id, value: isOn) in follows.entries) {
      expect(services.followed.contains(id), isOn, reason: 'подписка на $id');
    }
    final sense = ScreenSense(), now = DateTime(2026);
    for (var time = 0; time <= 24; time += 3) {
      await rest(3);
      await settlePictures(tester);
      sense.judge(ScreenSense.look()!, now.add(Duration(seconds: time)));
    }
    // На самом узком экране с крупным шрифтом пометка «Офлайн» сжимает имя канала, в Swift так же.
    final isCramped =
        services.settings.combatMode &&
        tester.view.physicalSize.width < 1200 &&
        tester.platformDispatcher.textScaleFactor > 1.2;
    final found = sense.told.where((what) => !(isCramped && what.contains('короткая надпись обрезана «Канал')));
    if (found.isNotEmpty) fail('${found.join('; ')}, на экране ${ScreenSense.look()!.title}');
  }

  Future<void> goHome() async {
    for (var step = 0; step < 12 && (services.isPlayerOpen || _hasPages); step++) {
      await tester.binding.handlePopRoute();
      await rest();
    }
    if (!services.isPlayerOpen && !_hasPages) return;
    fail('кнопкой «Назад» до вкладки не добраться: ${ScreenSense.look()!.title}');
  }

  bool get _hasPages =>
      (services.pages.navigators[services.pages.tab]!.currentState?.canPop() ?? false) ||
      Navigator.of(tester.element(find.byType(HomeShell, skipOffstage: false)), rootNavigator: true).canPop();

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    services.library.dispose();
    await rest(40);
    services.playback.dispose();
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    folder.deleteSync(recursive: true);
  }
}

List<int> get _seeds {
  final asked = Platform.environment['AXR_CHAOS']?.split(':').map(int.parse).toList();
  return asked == null ? List.generate(12, (index) => index + 1) : List.generate(asked[1], (index) => asked[0] + index);
}

void main() {
  setUpAll(loadFonts);
  for (final seed in _seeds) {
    testWidgets('наугад, номер $seed', (tester) async {
      final monkey = Monkey(tester, seed);
      addTearDown(() {
        if (monkey.story.isNotEmpty) printOnFailure('Номер $seed:\n  ${monkey.story.join('\n  ')}');
      });
      await monkey.start();
      for (var step = 0; step < 40; step++) {
        await monkey.act();
        await monkey.rest();
      }
      await monkey.judge();
      await monkey.goHome();
      await monkey.close();
    });
  }

  // Правильный вид экрана знать не нужно: ушли и вернулись — он обязан остаться прежним.
  testWidgets('туда и обратно: экран остаётся прежним', (tester) async {
    final monkey = Monkey(tester, 1);
    await monkey.start();
    monkey.services.settings.combatMode = false;
    await monkey.rest();
    final before = ScreenSense.look()!, upright = tester.view.physicalSize;
    Future<void> same(String way) async {
      await monkey.rest();
      final after = ScreenSense.look()!;
      expect(after.print, before.print, reason: '$way: было ${before.title}, стало ${after.title}');
    }

    for (final tab in ['AXR', 'Подписки', 'Вы']) {
      await tester.tap(find.text(tab).last);
      await monkey.rest();
      await tester.tap(find.text('Главная').last);
      await same('вкладка $tab');
    }
    await tester.tap(find.bySemanticsLabel(RegExp('^Поиск')).last);
    await monkey.rest();
    await tester.binding.handlePopRoute();
    await same('поиск');
    tester.view.physicalSize = upright.flipped;
    await monkey.rest();
    tester.view.physicalSize = upright;
    await same('поворот');
    await monkey.close();
  });
}
