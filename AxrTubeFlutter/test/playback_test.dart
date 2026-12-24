import 'dart:async';
import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/downloads/saved_sound.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/player/sponsors.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late Directory folder;
  late FakePlayer player;
  setUp(() => (folder, player) = (temporaryFolder(), FakePlayer()));
  tearDown(() => folder.deleteSync(recursive: true));

  Playback playback({Resolve? resolve, List<Sponsor> sponsors = const [], SavedSound? saved}) => Playback(
    player: player,
    resolve: resolve ?? (id, {audioOnly = false, lightest = false}) async => sourceOf(id),
    saved: (_) => saved,
    sponsorsOf: (_) async => sponsors,
    memory: SavedMap(File('${folder.path}/settings.json')),
  );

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
      resolve: (id, {audioOnly = false, lightest = false}) async {
        await (waiting[id] = Completer()).future;
        return sourceOf(id);
      },
    );
    final first = model.open(video('a')), second = model.open(video('b'));
    waiting['b']!.complete();
    await second;
    waiting['a']!.complete();
    await first;
    expect(player.opened, ['b']);
    expect(model.current?.id, 'b');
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
    expect(model.hasNext, isTrue);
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
    expect(model.watched(video('a')), closeTo(0.2, 0.001));
  });

  test('вставка пропускается, но вернуться в неё можно', () async {
    final model = playback(sponsors: [(start: const Duration(seconds: 30), end: const Duration(seconds: 60))]);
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
      resolve: (id, {audioOnly = false, lightest = false}) => throw const SocketException('нет сети'),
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
    player.say(const PlayerState(videoId: 'a', error: 'ERROR_IO'));
    expect(model.problem, contains('ERROR_IO'));
  });

  test('вставки читаются только для своего ролика', () {
    const answer =
        '[{"videoID":"b","segments":[{"segment":[1,2]}]},{"videoID":"a","segments":[{"segment":[5.5,9]},{"segment":[3,3]}]}]';
    expect(Sponsors.read(answer, 'a'), [(start: const Duration(milliseconds: 5500), end: const Duration(seconds: 9))]);
  });
}
