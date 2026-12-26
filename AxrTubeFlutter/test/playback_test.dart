import 'dart:async';
import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/downloads/saved_sound.dart';
import 'package:axrtube/player/picture_choice.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/player/repairs.dart';
import 'package:axrtube/player/sponsors.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late Directory folder;
  late FakePlayer player;
  setUp(() => (folder, player) = (temporaryFolder(), FakePlayer()));
  tearDown(() => folder.deleteSync(recursive: true));

  Playback playback({
    Resolve? resolve,
    List<Sponsor> sponsors = const [],
    SavedSound? saved,
    WatchPage page = const WatchPage(),
    void Function(Settings)? change,
  }) {
    final memory = SavedMap(File('${folder.path}/settings.json')), settings = Settings(memory);
    change?.call(settings);
    return Playback(
      player: player,
      settings: settings,
      pageOf: (_) async => page,
      resolve: resolve ?? (id, {audioOnly = false, lightest = false, excluded = const {}}) async => sourceOf(id),
      saved: (_) => saved,
      sponsorsOf: (_, _) async => sponsors,
      memory: memory,
      repairs: Repairs(step: Duration.zero),
    );
  }

  PlayerState at(String id, int seconds, {bool isPlaying = true, bool isEnded = false}) => PlayerState(
    videoId: id,
    isPlaying: isPlaying,
    isEnded: isEnded,
    position: Duration(seconds: seconds),
    duration: const Duration(minutes: 10),
  );

  test('опоздавший ответ не перебивает новый ролик', () async {
    final waiting = <String, Completer<void>>{};
    final model = playback(
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async {
        await (waiting[id] = Completer()).future;
        return sourceOf(id);
      },
    );
    final first = model.open(video('a'));
    await pumpEventQueue();
    final second = model.open(video('b'));
    await pumpEventQueue();
    waiting['b']!.complete();
    await second;
    waiting['a']!.complete();
    await first;
    expect(player.opened, ['b']);
    expect(model.current?.id, 'b');
  });

  test('YouTube не дал видео: играет скачанный звук, и экран об этом знает', () async {
    final saved = SavedSound(video: video('a'), file: File('${folder.path}/a.m4a'), size: 1, savedAt: DateTime(2026));
    var refuses = true;
    final model = playback(
      saved: saved,
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async {
        if (refuses) throw const SocketException('нет сети');
        final found = sourceOf(id);
        return PlayableSource(info: found.info, url: Uri.parse('https://media.test/a.m3u8'), agent: 'a', isHls: true);
      },
    );
    await model.open(video('a'));
    expect((model.withPicture, model.isSoundInstead, model.showsPicture), (true, true, false));
    refuses = false;
    await model.retry();
    player.say(const PlayerState(videoId: 'a', isPlaying: true, picture: (texture: 1, aspect: 1.5)));
    await pumpEventQueue();
    expect((model.isSoundInstead, model.showsPicture), (false, true));
  });

  test('очередь: конец ролика включает следующий один раз, кнопки блокировки листают', () async {
    final model = playback(), list = [video('a'), video('b'), video('c')];
    await model.open(list.first, from: list);
    player
      ..say(at('a', 600, isPlaying: false, isEnded: true))
      ..say(at('a', 600, isPlaying: false, isEnded: true));
    await pumpEventQueue();
    expect(player.opened, ['a', 'b']);
    player.say(at('b', 1));
    player.turning.add(true);
    await pumpEventQueue();
    player.say(at('c', 2));
    player.turning.add(false);
    await pumpEventQueue();
    expect(player.opened, ['a', 'b', 'c', 'b']);
    expect((model.queue.place, model.hasNext), (1, true));
  });

  test('место остановки помнится, а дослушанное начинается сначала', () async {
    final model = playback();
    await model.open(video('a'));
    player.say(at('a', 120));
    await model.open(video('b'));
    player.say(at('b', 595, isPlaying: false));
    await model.open(video('a'));
    await model.open(video('b'));
    expect(player.starts.map((time) => time.inSeconds), [0, 0, 120, 0]);
    expect(model.watched(video('a'))?.fraction, closeTo(0.2, 0.001));
  });

  test('вставка пропускается, но вернуться в неё можно', () async {
    final model = playback(
      sponsors: [(start: const Duration(seconds: 30), end: const Duration(seconds: 60), kind: SponsorKind.sponsor)],
    );
    await model.open(video('a'));
    player
      ..say(at('a', 29))
      ..say(at('a', 31))
      ..say(at('a', 35));
    expect(player.seeks, [const Duration(seconds: 60)]);
  });

  test('скачанный звук играет без сети', () async {
    final file = File('${folder.path}/a.m4a')..writeAsStringSync('звук');
    final model = playback(
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) =>
          throw const SocketException('нет сети'),
      saved: SavedSound(video: video('a'), file: file, size: 4, savedAt: DateTime(2026)),
    );
    await model.open(video('a'));
    expect((player.urls.single.scheme, model.problem), ('file', null));
  });

  test('экран открыли заново, пока служба играла', () async {
    final list = [video('a'), video('b')];
    await playback().open(list.first, from: list);
    final again = playback();
    player.say(at('чужой', 5));
    expect(again.current, isNull);
    player.say(at('a', 5));
    expect((again.current?.title, again.hasNext), ('Ролик a', true));
    await again.close();
    player.say(at('a', 5));
    expect((again.current, player.stops), (null, 1));
  });

  test('по ссылке название узнаёт плеер, ошибка видна человеку', () async {
    final model = playback();
    await model.open(video('a', title: ''));
    expect(model.current?.title, 'Название a');
    for (var attempt = 0; attempt <= 8; attempt++) {
      expect(model.problem, isNull);
      player.say(const PlayerState(videoId: 'a', error: 'ERROR_IO'));
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(model.problem, contains('ERROR_IO'));
    expect(player.opened, hasLength(9));
  });

  test('обрыв посреди ролика: другой источник с той же секунды, без сети ждём её', () async {
    final asked = <Set<String>>[];
    var isOffline = false;
    final model = playback(
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async {
        asked.add(excluded);
        if (isOffline) {
          isOffline = false;
          throw const SocketException('нет сети');
        }
        return sourceOf(id);
      },
    );
    Future<void> breakAt(int seconds) async {
      player
        ..say(at('a', seconds))
        ..say(
          PlayerState(
            videoId: 'a',
            position: Duration(seconds: seconds),
            error: 'ERROR_IO',
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    await model.open(video('a'));
    await breakAt(100);
    isOffline = true;
    await breakAt(101);
    expect(player.starts.map((time) => time.inSeconds), [0, 100, 101]);
    expect(asked.map((keys) => keys.length), [0, 0, 1, 1]);
    expect((model.problem, model.isOpening), (null, false));
    // На паузе обрыв не заставляет ролик заиграть.
    player.say(at('a', 102, isPlaying: false));
    player.say(const PlayerState(videoId: 'a', position: Duration(seconds: 102), error: 'ERROR_IO'));
    expect(model.isRepairing, isFalse);
    expect(model.problem, contains('ERROR_IO'));
  });

  test('сеть сменилась посреди ролика: короткий скачок не считается', () async {
    final settings = Settings(SavedMap(File('${folder.path}/s.json')))..dataSaver = DataSaver.cellular;
    var isCostly = false, isOnScreen = true;
    final choice = PictureChoice(settings, isMetered: () async => isCostly, isOnScreen: () => isOnScreen);
    final start = DateTime(2026);
    Future<bool> see(int second, {required bool costly}) {
      isCostly = costly;
      return choice.hasChanged(start.add(Duration(seconds: second)));
    }

    await choice.settle();
    for (final (second, costly) in [(0, true), (9, false), (13, true), (20, true)]) {
      expect(await see(second, costly: costly), isFalse);
    }
    expect((await see(29, costly: true), choice.isSoundOnly('a')), (true, true));
    await see(33, costly: false);
    isOnScreen = false;
    expect(await see(50, costly: false), isFalse);
    isOnScreen = true;
    expect((await see(54, costly: false), choice.isSoundOnly('a')), (true, false));
  });

  test('без очереди дальше идут рекомендации, но не по кругу', () async {
    final model = playback(page: WatchPage(related: [video('a'), video('b'), video('c')]));
    await model.open(video('a'));
    await model.next();
    await model.next();
    expect(player.opened, ['a', 'b', 'c']);
    await model.previous();
    expect(player.opened.last, 'b');
  });

  test('без автовоспроизведения конец ролика ничего не включает', () async {
    final model = playback(
      page: WatchPage(related: [video('b')]),
      change: (settings) => settings.autoplay = false,
    );
    await model.open(video('a'));
    player.say(at('a', 600, isPlaying: false, isEnded: true));
    await pumpEventQueue();
    expect(player.opened, ['a']);
  });

  test('боевой режим включает звук, выбор человека не перебивает его', () async {
    final kinds = <bool>[];
    final model = playback(
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async {
        kinds.add(audioOnly);
        return sourceOf(id);
      },
    );
    await model.open(video('a'));
    model.settings.combatMode = true;
    await pumpEventQueue();
    await model.setPicture(isOn: true);
    model.settings.combatMode = false;
    await pumpEventQueue();
    expect(kinds, [false, true, false]);
    // Обложка на экране блокировки стоит трафика.
    expect(player.covers, [true, false, true]);
  });

  test('с заблокированного адреса повторять не предлагают', () async {
    final model = playback(
      resolve: (_, {audioOnly = false, lightest = false, excluded = const {}}) => throw const Suspected(),
    );
    await model.open(video('a'));
    expect((model.isBlocked, model.needsSignIn, model.problem != null), (true, false, true));
  });

  test('таймер сна и пауза не включают то, что уже стоит', () async {
    final model = playback();
    await model.open(video('a'));
    player.say(at('a', 5));
    await model.pause();
    player.say(at('a', 5, isPlaying: false));
    await model.pause();
    expect(player.toggles, 1);
  });

  test('вставки читаются только для своего ролика', () {
    const answer =
        '[{"videoID":"b","segments":[{"category":"sponsor","segment":[1,2]}]},{"videoID":"a","segments":[{"category":"sponsor","segment":[5.5,9]},{"category":"sponsor","segment":[3,3]}]}]';
    expect(Sponsors.read(answer, 'a'), [
      (start: const Duration(milliseconds: 5500), end: const Duration(seconds: 9), kind: SponsorKind.sponsor),
    ]);
  });
}
