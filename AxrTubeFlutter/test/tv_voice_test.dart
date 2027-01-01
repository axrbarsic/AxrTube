import 'dart:io';
import 'dart:typed_data';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/dub/dub.dart';
import 'package:axrtube/dub/voice_pack.dart';
import 'package:axrtube/dub/voice_piece.dart';
import 'package:axrtube/dub/voice_post.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/player/receiver.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/transcript/transcripts.dart';
import 'package:axrtube/tv/tv_hold.dart';
import 'package:axrtube/tv/tv_host.dart';
import 'package:axrtube/tv/tv_voice.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'dub_test.dart' show PaperVoice, cue, settle, track;
import 'fakes.dart';
import 'neighbours_test.dart' show until;

/// Голос телевизора: помнит, что ему дали.
class PaperMouth implements VoiceMouth {
  final listened = <String>[], given = <VoicePiece>[];
  bool isThere = true;
  int stops = 0;

  @override
  Future<bool> listen(String id) async {
    listened.add(id);
    return true;
  }

  @override
  Future<bool> give(String id, VoicePiece piece) async {
    if (isThere) given.add(piece);
    return isThere;
  }

  @override
  Future<void> stop() async => stops++;
}

Playback playbackIn(Directory folder, String name) {
  final memory = SavedMap(File('${folder.path}/$name.json'));
  return Playback(
    player: FakePlayer(),
    settings: Settings(memory),
    resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async =>
        sourceOf(id, captions: [track('en')]),
    saved: (_) => null,
    pageOf: (_) async => const WatchPage(),
    sponsorsOf: (_, _) async => const [],
    memory: memory,
  );
}

VoicePiece piece(int index, {int size = 9000, String text = 'Фраза'}) => (
  index: index,
  start: Duration(seconds: index * 5),
  end: Duration(seconds: index * 5 + 5),
  text: '$text $index',
  sound: Uint8List.fromList(List.generate(size, (place) => (place * 7 + index) % 256)),
);

void main() {
  late Directory folder;
  late Playback there;
  late PaperMouth mouth;
  late TvHost host;
  late TvVoice voice;
  final orders = <Map<String, Object?>>[];

  Future<Object?> tell(Map<String, Object?> order) {
    orders.add(order);
    return host.obey({...order, 'hand': 'phone'});
  }

  void fresh() {
    voice = host.voice = TvVoice(there, mouth);
  }

  setUp(() async {
    folder = temporaryFolder();
    orders.clear();
    there = playbackIn(folder, 'tv');
    mouth = PaperMouth();
    host = TvHost(there);
    fresh();
    await there.open(video('a'));
    there.state.value = const PlayerState(videoId: 'a', isPlaying: true);
  });
  tearDown(() {
    there.dispose();
    folder.deleteSync(recursive: true);
  });

  group('дорога к телевизору', () {
    test('фраза идёт короткими частями и собирается в точности, первой — та, что прозвучит раньше', () async {
      final post = VoicePost(tell, place: () => const Duration(seconds: 12), onLost: () => fail('ничего не терялось'))
        ..begin('a');
      for (final index in [1, 9, 4, 3]) {
        post.add('a', piece(index));
      }
      post.add('b', piece(5));
      await until(() => mouth.given.length == 4);
      expect(
        [for (final one in mouth.given) one.index],
        [3, 4, 9, 1],
        reason: 'прошедшее не держит то, что ещё прозвучит',
      );
      expect(mouth.given[2].sound, piece(9).sound);
      expect(orders.where((one) => one['index'] == 9), hasLength(3));
      expect([for (final one in orders) '${one['data'] ?? ''}'.length].every((size) => size < 5600), isTrue);
      expect(mouth.listened, ['a'], reason: 'голос начинается один раз');
      post.stop();
      await settle();
      expect(mouth.stops, 1);
      expect(voice.words.value, isNull);
    });

    test('медленная дорога: опоздавшая фраза уступает той, что ещё успеет', () async {
      var place = Duration.zero;
      final post = VoicePost(
        (order) async {
          // Каждая часть едет дольше, чем телефон ждал.
          if (order['data'] != null) place += const Duration(seconds: 3);
          return tell(order);
        },
        place: () => place,
        onLost: () => fail('ничего не терялось'),
      )..begin('a');
      for (final index in [0, 1, 2, 3]) {
        post.add('a', piece(index, size: 12000));
      }
      await until(() => mouth.given.length == 4);
      final order = [for (final one in mouth.given) one.index];
      expect(order.first, isNot(0), reason: 'начатая фраза опаздывала и пропустила вперёд следующую');
      expect(order.toSet(), {0, 1, 2, 3}, reason: 'опоздавшее тоже доедет: вдруг перемотают назад');
      expect([for (final one in mouth.given) one.sound.length], everyElement(12000));
      post.stop();
    });

    test('большой запас ждёт на телефоне: телевизору уходит только близкое', () async {
      var place = Duration.zero;
      final post = VoicePost(
        tell,
        place: () => place,
        onLost: () => fail('ничего не терялось'),
        pause: const Duration(milliseconds: 1),
      )..begin('a');
      post
        ..add('a', piece(100))
        ..add('a', piece(1));
      await until(() => mouth.given.isNotEmpty);
      await settle();
      expect([for (final one in mouth.given) one.index], [1]);
      expect(post.waiting, 1);
      place = const Duration(minutes: 5);
      await until(() => mouth.given.length == 2);
      expect(mouth.given.last.index, 100);
      post.stop();
    });

    test('ответ потерялся: часть уходит ещё раз, а звук не портится', () async {
      var turn = 0;
      final post = VoicePost(
        (order) async {
          final answer = await tell(order);
          return (turn++).isOdd ? null : answer;
        },
        place: () => Duration.zero,
        onLost: () => fail('ничего не терялось'),
        pause: Duration.zero,
      )..begin('a');
      post.add('a', piece(0));
      await until(() => mouth.given.isNotEmpty);
      await settle();
      expect(mouth.given.first.sound, piece(0).sound);
      post.stop();
    });

    test('приложение на телевизоре перезапустили: телефон узнаёт, что голос надо начать сначала', () async {
      var lost = 0;
      final post = VoicePost(tell, place: () => Duration.zero, onLost: () => lost++)..begin('a');
      post.add('a', piece(0));
      await until(() => mouth.given.length == 1);
      fresh();
      post.add('a', piece(1));
      await until(() => lost == 1);
      post
        ..begin('a')
        ..add('a', piece(1));
      await until(() => mouth.given.length == 2);
      mouth.isThere = false;
      post.add('a', piece(2));
      await until(() => lost == 2);
      post.stop();
    });
  });

  group('телевизор', () {
    test('стенограмма идёт за присланным голосом, другой ролик её убирает', () async {
      final post = VoicePost(tell, place: () => Duration.zero, onLost: () {})..begin('a');
      post.add('a', piece(2));
      await until(() => mouth.given.isNotEmpty);
      await settle();
      expect(voice.words.value!.cues.single.text, 'Фраза 2');
      voice.hear((
        id: 'a',
        supply: Duration.zero,
        ratio: 0,
        talks: true,
        plan: {2: (start: const Duration(seconds: 11), end: const Duration(seconds: 14))},
        error: null,
      ));
      expect(voice.words.value!.cues.single.start, const Duration(seconds: 11));
      expect(voice.talks.value, isTrue, reason: 'знак в углу горит');
      await there.open(video('b'));
      expect(voice.words.value, isNull);
      expect(voice.talks.value, isNull);
      expect(mouth.stops, 1);
      post.stop();
    });

    test('фразы кончились: знак гаснет, а если пропал телефон, об этом сказано', () async {
      var isHere = true;
      voice = host.voice = TvVoice(there, mouth, isPhoneHere: () => isHere);
      final post = VoicePost(tell, place: () => Duration.zero, onLost: () {})..begin('a');
      post.add('a', piece(2));
      await until(() => mouth.given.isNotEmpty);
      await settle();
      void at(int seconds) {
        there.state.value = PlayerState(
          videoId: 'a',
          isPlaying: true,
          position: Duration(seconds: seconds),
        );
        voice.hear((id: 'a', supply: Duration.zero, ratio: 0, talks: false, plan: const {}, error: null));
      }

      at(20);
      expect((voice.talks.value, voice.isLost.value), (false, false), reason: 'диктор просто молчит');
      at(26);
      expect((voice.talks.value, voice.isLost.value), (null, false));
      isHere = false;
      at(27);
      expect(voice.isLost.value, isTrue);
      post.add('a', piece(6));
      await until(() => mouth.given.length == 2);
      await settle();
      at(29);
      expect((voice.talks.value, voice.isLost.value), (false, false), reason: 'телефон вернулся');
      post.stop();
    });

    test('чужой пульт, чужой ролик и ерунда голосом не становятся', () async {
      await host.obey({'do': 'take', 'hand': 'phone'});
      final other = await host.obey({'do': 'voice', 'run': 'x', 'begin': true, 'hand': 'other'});
      expect(other, containsPair('whose', 'other'));
      expect(other, isNot(contains('voice')));
      expect(await tell({'do': 'voice', 'run': 'x', 'size': 1 << 30}), containsPair('voice', null));
      final post = VoicePost(tell, place: () => Duration.zero, onLost: () {})..begin('b');
      post.add('b', piece(0));
      await settle();
      expect(mouth.listened, isEmpty);
      post.stop();
    });
  });

  test('ролик ушёл на телевизор: голос готовится для него, вернулся — звучит на телефоне', () async {
    final here = playbackIn(folder, 'phone'), nobody = MockClient((_) async => http.Response('', 404));
    final link = PaperVoice(), pack = VoicePack(Directory('${folder.path}/voice'), nobody, link.hash, files: const []);
    final transcripts = Transcripts(InnerTube(nobody), saved: (_) => null)
      ..given = (_) async => [cue(0, 2000, 'Это русский текст ролика.')];
    var canTalk = false;
    here.settings.russianVoice = true;
    final dub = Dub(
      here,
      transcripts,
      here.settings,
      link,
      pack,
      onNotice: fail,
      tellTv: tell,
      canTvTalk: () => canTalk,
    );
    PlayerState at(int seconds, [ReceiverStage? stage]) => PlayerState(
      videoId: 'a',
      isPlaying: true,
      position: Duration(seconds: seconds),
      receiver: stage == null ? null : Receiver(stage, 'ТВ', isApp: true),
    );
    final Video a = video('a');
    await here.open(a);
    here.state.value = at(1);
    await settle();
    expect(link.away, [false]);

    here.state.value = at(2, ReceiverStage.playing);
    expect(dub.stage, DubStage.idle, reason: 'прежняя версия телевизора голоса не умеет');
    canTalk = true;
    here.state.value = at(3, ReceiverStage.playing);
    await settle();
    expect(link.away, [false, true]);
    here.state.value = at(4, ReceiverStage.playing);
    expect(link.places.last, const Duration(seconds: 4));
    link.hand('a', piece(1));
    await until(() => mouth.given.length == 1);

    canTalk = false;
    here.state.value = at(5, ReceiverStage.failed);
    await settle();
    expect(link.away, hasLength(2), reason: 'связь ненадолго пропала, начатое не бросаем');

    here.state.value = at(6);
    await settle();
    expect(link.away, [false, true, false]);
    expect(mouth.stops, 1, reason: 'на телевизоре голос замолчал');
    dub.dispose();
    here.dispose();
  });

  test('телефон не засыпает, пока озвучивает для телевизора, а на паузе и после отпускает', () async {
    final here = playbackIn(folder, 'phone'), asked = <bool>[];
    var isTalking = true, changes = 0;
    final hold = TvHold(
      here,
      isTalking: () => isTalking,
      keep: ({required isNeeded}) async => asked.add(isNeeded),
      onChange: () => changes++,
      patience: const Duration(milliseconds: 30),
    );
    void see({required bool isPlaying, ReceiverStage? stage = ReceiverStage.playing}) => here.state.value = PlayerState(
      videoId: 'a',
      isPlaying: isPlaying,
      receiver: stage == null ? null : Receiver(stage, 'ТВ', isApp: true),
    );
    see(isPlaying: true, stage: null);
    expect(asked, isEmpty, reason: 'ролик играет на телефоне');
    see(isPlaying: true);
    expect((asked.join(','), hold.isOn), ('true', true));
    see(isPlaying: false);
    see(isPlaying: true);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(hold.isOn, isTrue, reason: 'короткая пауза между роликами не в счёт');
    hold.look(isBack: true);
    expect(asked, [true, true], reason: 'с экрана просим заново');
    see(isPlaying: false);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(asked, [true, true, false]);
    see(isPlaying: true);
    isTalking = false;
    hold.look();
    expect((asked.last, changes), (false, 4));
    hold.dispose();
    here.dispose();
  });
}
