import 'dart:async';
import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/look/glow.dart';
import 'package:axrtube/player/background_pause.dart';
import 'package:axrtube/player/kept_streams.dart';
import 'package:axrtube/player/next_ahead.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/player/stream_store.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:axrtube/youtube/player_info.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

class _Store implements StreamStore {
  final kept = <String>{}, whole = <String>{}, prepared = <String>[];

  @override
  Future<bool> has(String videoId) async => kept.contains(videoId);
  @override
  Future<bool> isWhole(String videoId, {required bool audioOnly}) async => whole.contains(videoId);
  @override
  Future<void> prepare(PlayableSource source) async => prepared.add(source.info.videoId);
  @override
  Future<int> size() async => 0;
  @override
  Future<void> setLimit(int megabytes) async {}
  @override
  Future<void> clear() async => kept.clear();
}

PlayableSource _source(String id, {bool isHls = true, bool isLive = false}) => PlayableSource(
  info: PlayerInfo(
    videoId: id,
    title: 'Ролик $id',
    channel: 'Канал',
    duration: const Duration(minutes: 10),
    isLive: isLive,
    hls: null,
    formats: const [],
  ),
  url: Uri.parse('https://example.com/$id'),
  agent: 'axr',
  isHls: isHls,
);

void main() {
  late Directory folder;
  late FakePlayer player;
  late _Store store;
  late Settings settings;
  late Playback playback;
  var isOffline = false;
  Completer<PlayableSource>? slow;

  setUp(() {
    folder = temporaryFolder();
    player = FakePlayer();
    store = _Store();
    isOffline = false;
    slow = null;
    final memory = SavedMap(File('${folder.path}/settings.json'));
    settings = Settings(memory);
    playback = Playback(
      player: player,
      settings: settings,
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async =>
          isOffline ? throw const Unavailable('нет сети') : slow?.future ?? _source(id),
      saved: (_) => null,
      sponsorsOf: (_, _) async => const [],
      memory: memory,
      streams: KeptStreams(store, SavedMap(File('${folder.path}/streams.json'))),
      pageOf: (_) async => const WatchPage(),
    );
  });
  tearDown(() {
    playback.dispose();
    folder.deleteSync(recursive: true);
  });

  PlayerState at(
    String id, {
    int position = 10,
    int buffered = 60,
    List<Stretch> kept = const [],
    bool isWhole = false,
  }) => PlayerState(
    videoId: id,
    isPlaying: true,
    position: Duration(seconds: position),
    buffered: Duration(seconds: buffered),
    duration: const Duration(minutes: 10),
    kept: kept,
    isWhole: isWhole,
  );

  test('без сети недавно смотренный ролик открывается из кэша', () async {
    await playback.open(video('a'));
    isOffline = true;
    await playback.open(video('b'));
    expect(playback.problem, isNotNull);
    store.kept.add('a');
    await playback.open(video('a'));
    expect((playback.problem, playback.source!.isKept), (null, true));
    expect(player.urls.last, Uri.parse('https://example.com/a'));
  });

  testWidgets('ролик, который лежит целиком, ждёт YouTube четыре секунды и играет с диска', (tester) async {
    await playback.open(video('a'));
    store
      ..kept.add('a')
      ..whole.add('a');
    slow = Completer();
    unawaited(playback.open(video('a')));
    await tester.pump(const Duration(seconds: 3));
    expect(playback.isOpening, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect((playback.isOpening, playback.source!.isKept), (false, true));
  });

  test('адреса помнятся только для записей и не копятся без конца', () {
    final notes = SavedMap(File('${folder.path}/notes.json')), kept = KeptStreams(store, notes);
    kept.note(_source('live', isLive: true), audioOnly: false);
    expect(notes.keys, isEmpty);
    for (var index = 0; index < KeptStreams.limit + 20; index++) {
      kept.note(_source('v$index'), audioOnly: index.isEven);
    }
    expect(notes.keys, hasLength(KeptStreams.limit));
    expect(notes['v${KeptStreams.limit + 19}'], isNotNull);
  });

  test('следующий ролик готовится один раз и только когда текущему хватает запаса', () async {
    NextAhead(
      playback,
      settings,
      (id, {audioOnly = false, lightest = false, excluded = const {}}) async => _source(id),
      store,
    );
    await playback.open(video('a'), from: [video('a'), video('b')]);
    player.say(at('a', isWhole: true));
    await pumpEventQueue();
    expect(store.prepared, isEmpty, reason: 'настройка выключена');
    settings.preparesNext = true;
    player.say(at('a'));
    await pumpEventQueue();
    expect(store.prepared, isEmpty, reason: 'запаса всего на минуту');
    player
      ..say(at('a', kept: [(from: Duration.zero, to: const Duration(minutes: 4))]))
      ..say(at('a', isWhole: true));
    await pumpEventQueue();
    expect(store.prepared, ['b']);
  });

  test('запас считается вместе с кэшем, скачанный целиком не требует сети', () async {
    await playback.open(video('a'));
    player.say(at('a', kept: [(from: const Duration(minutes: 8), to: const Duration(minutes: 9))]));
    expect((playback.supply, playback.isFullyLoaded), (const Duration(seconds: 50), false));
    player.say(at('a', kept: [(from: Duration.zero, to: const Duration(minutes: 5))]));
    expect(playback.supply, const Duration(seconds: 290));
    player.say(at('a', isWhole: true));
    expect((playback.supply, playback.isFullyLoaded), (const Duration(seconds: 590), true));
  });

  test('состояние плеера читает отрезки кэша', () {
    final state = PlayerState.read(const {
      'kept': <double>[0, 12.5, 60, 70],
      'whole': true,
    });
    expect(state.kept, hasLength(2));
    expect((state.kept.first.to, state.isWhole), (const Duration(milliseconds: 12500), true));
  });

  testWidgets('без фонового воспроизведения звук умолкает, когда приложение свернули', (tester) async {
    await playback.open(video('a'));
    player.say(at('a'));
    final watch = BackgroundPause(playback, settings);
    addTearDown(watch.dispose);
    void go(List<AppLifecycleState> states) => states.forEach(tester.binding.handleAppLifecycleStateChanged);
    go([AppLifecycleState.inactive, AppLifecycleState.hidden]);
    expect(player.toggles, 0);
    go([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    settings.playsInBackground = false;
    go([AppLifecycleState.inactive]);
    expect(player.toggles, 0, reason: 'окошко с видео ещё на экране');
    go([AppLifecycleState.hidden]);
    expect(player.toggles, 1);
    go([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    unawaited(playback.close());
  });

  test('вспышка быстро загорается и плавно гаснет', () {
    expect(Glow.heat(0), 0);
    expect(Glow.heat(0.07), 1);
    expect(Glow.heat(0.4), inExclusiveRange(0, 1));
    expect(Glow.heat(0.83), 0);
    expect(Glow.heat(0.05, isCalm: true), 0.58);
  });
}
