import 'dart:async';
import 'dart:io';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/downloads/sound_library.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/neighbours/beacon.dart';
import 'package:axrtube/neighbours/borrower.dart';
import 'package:axrtube/neighbours/lender.dart';
import 'package:axrtube/neighbours/neighbourhood.dart';
import 'package:axrtube/neighbours/seal.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/player/receiver.dart';
import 'package:axrtube/tv/tv_link.dart';
import 'package:axrtube/tv/tv_news.dart';
import 'package:axrtube/tv/tv_player.dart';
import 'package:axrtube/tv/tv_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';
import 'neighbours_test.dart' show Street, hash, until;

/// Приложение целиком с поддельным плеером; сети нет.
class Room {
  Room({bool isTv = false}) {
    services = Services(
      device: device,
      player: player,
      client: MockClient((_) async => http.Response('', 404)),
      folder: folder,
    )..isTv = isTv;
  }

  final folder = temporaryFolder(), player = FakePlayer();
  late final device = FakeDevice(folder);
  late final Services services;

  void say(String id, int seconds, {bool isPlaying = true, bool isEnded = false}) => player.say(
    PlayerState(
      videoId: id,
      isPlaying: isPlaying,
      isEnded: isEnded,
      position: Duration(seconds: seconds),
      duration: const Duration(minutes: 10),
    ),
  );
}

/// Телевизор без сети: отвечает, что велят, и помнит просьбы.
class PaperTv {
  final orders = <Map<String, Object?>>[];
  TvNews? news = const TvNews();

  Future<Object?> tell(Map<String, Object?> order) async {
    if (order['do'] != 'look') orders.add(order);
    if (order['do'] == 'stop' && news != null) news = const TvNews();
    return news?.toMap();
  }
}

void _nobody(Address from, {required bool hasNews}) {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  const every = Duration(milliseconds: 10);

  group('пульт', () {
    late FakePlayer phone;
    late TvPlayer tv;
    late PaperTv paper;
    late List<PlayerState> seen;
    setUp(() {
      (phone, paper, seen) = (FakePlayer(), PaperTv(), []);
      tv = TvPlayer(phone, every: every)..current = () => video('a');
      tv.states.listen(seen.add);
    });
    tearDown(() => tv.dispose());

    test('место с телефона уходит на телевизор, а сам телефон замолкает', () async {
      phone.say(const PlayerState(videoId: 'a', isPlaying: true, position: Duration(seconds: 70)));
      await tv.connect(paper.tell);
      expect(phone.stops, 1);
      expect(seen.last.position, const Duration(seconds: 70));
      expect(seen.last.receiver?.stage, ReceiverStage.connecting);
      await tv.open(tv.sourceOf('a'), start: const Duration(seconds: 70));
      expect((paper.orders.single['do'], paper.orders.single['at']), ('open', 70000));
      expect(phone.opened, isEmpty);
    });

    test('кнопки становятся просьбами, пауза не путается с пуском', () async {
      paper.news = TvNews(video: video('a'), isPlaying: true, position: const Duration(seconds: 5));
      await tv.connect(paper.tell);
      await tv.open(tv.sourceOf('a'));
      await tv.toggle();
      paper.news = TvNews(video: video('a'), position: const Duration(seconds: 5));
      await tv.seek(const Duration(seconds: 9));
      await tv.toggle();
      expect([for (final order in paper.orders) order['do']], ['open', 'pause', 'seek', 'play']);
      expect((phone.toggles, phone.seeks.length), (0, 0));
    });

    test('телевизор замолчал: ошибка видна, «Повторить» шлёт ролик с того же места', () async {
      paper.news = TvNews(video: video('a'), isPlaying: true, position: const Duration(seconds: 90));
      await tv.connect(paper.tell);
      await tv.open(tv.sourceOf('a'));
      paper.news = null;
      await until(() => seen.last.receiver?.stage == ReceiverStage.failed);
      expect((seen.last.isPlaying, seen.last.position), (false, const Duration(seconds: 90)));
      await tv.retryReceiver();
      expect((paper.orders.last['do'], paper.orders.last['at']), ('open', 90000));
    });

    test('приложение свернули: телевизор не виноват, а по возвращении о нём сразу спрашивают', () async {
      paper.news = TvNews(video: video('a'), isPlaying: true, position: const Duration(seconds: 90));
      await tv.connect(paper.tell);
      await tv.open(tv.sourceOf('a'));
      var isAway = true;
      tv.isAway = () => isAway;
      paper.news = null;
      await Future<void>.delayed(every * 20);
      expect(seen.last.receiver?.stage, ReceiverStage.playing);
      isAway = false;
      paper.news = TvNews(video: video('a'), position: const Duration(seconds: 200));
      tv.wakeUp();
      await until(() => seen.last.position == const Duration(seconds: 200));
    });

    test('язык звука уходит вместе с роликом, а новый — сразу', () async {
      await tv.setSound('ru');
      paper.news = TvNews(
        video: video('a'),
        isPlaying: true,
        sounds: const [(language: 'ru', name: 'русский', isOriginal: false, isSelected: true)],
      );
      await tv.connect(paper.tell);
      await tv.open(tv.sourceOf('a'));
      expect(paper.orders.last['language'], 'ru');
      await until(() => seen.last.sounds.isNotEmpty);
      expect(TvNews.read(paper.news!.toMap())?.sounds.single.isSelected, isTrue);
      await tv.setSound('ru');
      await tv.setSound('en');
      expect([for (final order in paper.orders) order['do']], ['open', 'sound']);
      final room = Room(isTv: true);
      await room.services.tvHost.obey(paper.orders.last);
      expect(room.services.settings.soundLanguage, 'en');
    });

    test('ролик закрыли с пульта: «Пуск» на телефоне продолжает с того же места', () async {
      paper.news = TvNews(video: video('a'), isPlaying: true, position: const Duration(seconds: 40));
      await tv.connect(paper.tell);
      await tv.open(tv.sourceOf('a'));
      await until(() => seen.last.isPlaying);
      paper.news = const TvNews();
      await until(() => !seen.last.isPlaying);
      await tv.toggle();
      expect((paper.orders.last['do'], paper.orders.last['at']), ('open', 40000));
    });
  });

  test(
    'ролик уходит на телевизор, тот сам включает следующий, телефон идёт за ним и забирает обратно',
    () async {
      final street = Street(), phone = Room(), tv = Room(isTv: true);
      Neighbourhood near(Room one, {bool isTv = false}) => Neighbourhood(
        library: SoundLibrary(one.folder, one.device, http.Client(), (_) => throw UnimplementedError()),
        beacon: street,
        client: http.Client(),
        folder: one.folder,
        freeSpace: one.device.freeSpace,
        hash: hash,
        keyOf: () => 'общий',
        isAllowed: () async => true,
        isOnScreen: () => true,
        system: isTv ? Neighbourhood.tvSystem : 'iPhone',
        onOrder: isTv ? one.services.tvHost.obey : null,
      );
      final screen = near(tv, isTv: true), hand = phone.services.neighbours = near(phone);
      await screen.refresh();
      await hand.refresh();
      await until(() => hand.hasTv.value);
      expect(screen.hasTv.value, isFalse, reason: 'телефон телевизором не считается');

      final remote = phone.services.playback, shown = tv.services.playback;
      unawaited(remote.open(video('a'), from: [video('a'), video('b')]));
      await until(() => !remote.isOpening);
      phone.say('a', 60);
      await until(() => remote.state.value.position.inSeconds == 60);
      await phone.services.turnTv();
      expect((shown.current?.id, shown.queue.next?.id), ('a', 'b'));
      expect(shown.places['a'], const Duration(seconds: 60));

      await until(() => !shown.isOpening);
      unawaited(shown.open(video('b'), from: [video('a'), video('b')]));
      await until(() => remote.current?.id == 'b');
      expect(remote.queue.place, 1);
      await until(() => !remote.isOpening);

      await phone.services.turnTv();
      await until(() => shown.current == null);
      expect((remote.current?.id, remote.state.value.receiver), ('b', null));
      await screen.dispose();
      await hand.dispose();
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );

  test('фильм, который до телевизора не дойдёт, играет на телефоне, а телевизор показывает своё дальше', () async {
    final phone = Room(), services = phone.services, paper = PaperTv();
    paper.news = TvNews(video: video('a'), isPlaying: true);
    final film = (await services.cinema.keep({'uri': 'file:///tmp/film.mkv', 'name': 'film.mkv', 'size': 5})).video;
    services.mayLend = (_) => false;
    await services.tv.connect(paper.tell, showsOwn: true);
    await services.playback.watch(film);
    await until(() => phone.player.opened.isNotEmpty);
    expect(services.tv.isOn, isFalse);
    expect([for (final order in paper.orders) order['do']], isNot(contains('stop')));
    // Фильм ещё не пошёл, но пульт его уже не перебьёт, и кнопка AXR объясняет, в чём дело.
    await services.rejoinTv();
    await services.turnTv();
    expect(services.tv.isOn, isFalse);
    expect(services.toasts.value, contains('сначала скачайте'));
  });

  test('без верной подписи телевизор не слушается, а телефон командовать собой не даёт', () async {
    final heard = <Object?>[];
    Future<Object?> obey(Object? order) async {
      heard.add(order);
      return const <String, Object?>{};
    }

    final folder = temporaryFolder();
    final tv = Lender(Seal('ключ', hash), about: () => null, soundOf: (_) => null, onVisit: _nobody, onOrder: obey);
    final phone = Lender(Seal('ключ', hash), about: () => null, soundOf: (_) => null, onVisit: _nobody);
    final (tvAt, phoneAt) = ((host: '127.0.0.1', port: await tv.open()), (host: '127.0.0.1', port: await phone.open()));
    Borrower as(String key) => Borrower(http.Client(), Seal(key, hash), folder, () async => 1 << 30);
    expect(await as('чужой').tell(tvAt, {'do': 'stop'}), isNull);
    expect(heard, isEmpty);
    expect(await as('ключ').tell(tvAt, {'do': 'stop'}), isNotNull);
    expect(heard, hasLength(1));
    expect(await as('ключ').tell(phoneAt, {'do': 'stop'}), isNull);
    await tv.close();
    await phone.close();
  });

  testWidgets('на телевизоре только полный экран: ни окошка, ни звука без картинки', (tester) async {
    final tv = Room(isTv: true), playback = tv.services.playback;
    void go(List<AppLifecycleState> states) => states.forEach(tester.binding.handleAppLifecycleStateChanged);
    playback.current = video('a');
    await tester.pumpWidget(AxrTubeApp(services: tv.services));
    void play({bool isPlaying = true}) =>
        tv.player.say(PlayerState(videoId: 'a', isPlaying: isPlaying, picture: (texture: 1, aspect: 1.8)));
    play();
    expect(tv.device.allowed.nonNulls, isEmpty);

    go([AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
    play(isPlaying: false);
    await tester.pump(const Duration(seconds: 10));
    expect(tv.device.forwards, 0, reason: 'ушли сами: не мешаем');

    play();
    await tester.pump(const Duration(seconds: 3));
    expect(tv.device.forwards, 1);
    final toggles = tv.player.toggles;
    await tester.pump(const Duration(seconds: 5));
    expect(tv.player.toggles, toggles + 1, reason: 'на экран не пустили');

    play(isPlaying: false);
    await tv.services.tvHost.obey({'do': 'play', 'hand': 'телефон'});
    expect(tv.device.forwards, 2);
    go([AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 31));
  });

  testWidgets('пульт телевизора: пауза, перемотка, «назад» закрывает ролик', (tester) async {
    final tv = Room(isTv: true), playback = tv.services.playback;
    await tester.runAsync(() async {
      playback.current = video('a');
    });
    await tester.pumpWidget(AxrTubeApp(services: tv.services));
    expect(find.byType(TvScreen), findsOneWidget);
    tv.say('a', 100);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(tv.device.screens, [true]);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(tv.player.toggles, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(tv.player.seeks, [const Duration(seconds: 110)]);
    playback.state.value = PlayerState(
      videoId: 'a',
      isPlaying: true,
      position: const Duration(seconds: 100),
      duration: const Duration(hours: 2),
    );
    final before = tv.player.seeks.length;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    for (var turn = 0; turn < 20; turn++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    final steps = [
      for (var at = before + 1; at < tv.player.seeks.length; at++)
        (tv.player.seeks[at] - tv.player.seeks[at - 1]).inSeconds.abs(),
    ];
    expect(tv.player.seeks.last - const Duration(seconds: 100), greaterThanOrEqualTo(const Duration(seconds: 60)));
    expect(steps, isNotEmpty);
    expect(find.text('Ролик a'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(playback.current, isNull);
    await tester.pump(const Duration(seconds: 5));
    expect(tv.device.screens, [true], reason: 'телефон может прислать следующий');
    await tester.pump(const Duration(minutes: 31));
    expect(tv.device.screens, [true, false]);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 3));
  });
}
