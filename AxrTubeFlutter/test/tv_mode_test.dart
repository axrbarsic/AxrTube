import 'dart:async';

import 'package:axrtube/feed/marks.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/player/receiver.dart';
import 'package:axrtube/effects/scope_style.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/transcript/transcript_style.dart';
import 'package:axrtube/transcript/web_vtt.dart';
import 'package:axrtube/tv/one_stream.dart';
import 'package:axrtube/tv/tv_effects.dart';
import 'package:axrtube/tv/tv_mode.dart';
import 'package:axrtube/tv/tv_news.dart';
import 'package:axrtube/tv/tv_player.dart';
import 'package:axrtube/tv/tv_stage.dart';
import 'package:axrtube/tv/tv_wish.dart';
import 'package:axrtube/tv/tv_words.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'neighbours_test.dart' show until;
import 'tv_test.dart' show PaperTv, Room;

const _cues = [
  Cue(start: Duration(seconds: 1), end: Duration(seconds: 3), text: 'Привет, мир', shownAt: Duration(seconds: 1)),
  Cue(
    start: Duration(seconds: 4),
    end: Duration(seconds: 6),
    text: 'ещё слова',
    shownAt: Duration(milliseconds: 3900),
    wordStarts: [Duration(seconds: 4), Duration(seconds: 5)],
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('кнопка отвечает сразу', () {
    test('пауза видна до ответа, старый ответ её не отменяет, второе нажатие не путается', () async {
      final phone = FakePlayer(), paper = PaperTv(), seen = <PlayerState>[];
      final tv = TvPlayer(phone, every: const Duration(milliseconds: 10))..current = () => video('a');
      tv.states.listen(seen.add);
      addTearDown(tv.dispose);
      paper.news = TvNews(video: video('a'), isPlaying: true, position: const Duration(seconds: 5));
      await tv.connect(paper.tell);
      await tv.open(tv.sourceOf('a'));
      await until(() => seen.last.isPlaying);
      final asked = tv.toggle();
      expect(seen.last.isPlaying, isFalse);
      await asked;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(seen.last.isPlaying, isFalse, reason: 'телевизор ещё отвечает по-старому');
      await tv.toggle();
      expect(seen.last.isPlaying, isTrue);
      expect([for (final one in paper.orders) one['do']], ['open', 'pause', 'play']);
      unawaited(tv.seek(const Duration(seconds: 100)));
      expect(seen.last.position, const Duration(seconds: 100));
    });

    test('телевизор не послушался: через срок показываем правду', () async {
      final wish = TvWish(patience: const Duration(milliseconds: 30))..play(isOn: false);
      final news = TvNews(video: video('a'), isPlaying: true);
      expect(wish.over(news).isPlaying, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(wish.over(news).isPlaying, isTrue);
    });

    test('зависший вопрос не останавливает рассказ телевизора навсегда', () async {
      final phone = FakePlayer(), seen = <PlayerState>[];
      final tv = TvPlayer(phone, every: const Duration(milliseconds: 10))..current = () => video('a');
      tv.states.listen(seen.add);
      addTearDown(tv.dispose);
      var isBroken = false;
      await tv.connect((order) async {
        if (isBroken) throw Exception('связь порвалась');
        return TvNews(
          video: video('a'),
          isPlaying: true,
          position: Duration(seconds: seen.length),
        ).toMap();
      });
      await tv.open(tv.sourceOf('a'));
      await until(() => seen.last.isPlaying);
      isBroken = true;
      await Future<void>.delayed(const Duration(milliseconds: 25));
      isBroken = false;
      final before = seen.length;
      await until(() => seen.length > before + 2);
    });
  });

  test('карточка: загрузка не пауза, а на телевизоре так и сказано', () {
    final playback = Room().services.playback..current = video('a');
    NowPlaying? mark(PlayerState state) {
      playback.state.value = state;
      return NowPlaying.of(video('a'), playback);
    }

    const tv = Receiver(ReceiverStage.playing, 'Телевизор', isApp: true);
    playback.isWanted = true;
    expect(mark(const PlayerState(videoId: 'a', isLoading: true)), NowPlaying.playing);
    expect(mark(const PlayerState(videoId: 'a', isPlaying: true, receiver: tv)), NowPlaying.onTv);
    expect(mark(const PlayerState(videoId: 'a', isLoading: true, receiver: tv)), NowPlaying.onTv);
    playback.isWanted = false;
    expect(mark(const PlayerState(videoId: 'a', receiver: tv)), NowPlaying.paused);
  });

  group('боевой режим на телевизоре', () {
    test('телефон велит включить и выключить, прежнюю версию не беспокоит', () async {
      final phone = Room(), paper = PaperTv(), services = phone.services;
      Iterable<Object?> modes() => paper.orders.where((one) => one['do'] == 'mode').map((one) => one['combat']);
      Future<void> look({required bool? combat}) async {
        paper.news = TvNews(
          video: video('a'),
          isPlaying: true,
          mode: combat == null ? null : {...TvMode.of(services.settings), 'combat': combat},
        );
        services.tv.wakeUp();
        await pumpEventQueue();
      }

      await services.tv.connect(paper.tell);
      addTearDown(() => services.tv.disconnect(stops: false));
      unawaited(services.playback.open(video('a')));
      await until(() => paper.orders.any((one) => one['do'] == 'open'));
      expect(
        (paper.orders.firstWhere((one) => one['do'] == 'open')['mode']! as Map)['combat'],
        services.settings.combatMode,
      );
      services.settings.combatMode = true;
      await look(combat: null);
      expect(modes(), isEmpty);
      await look(combat: false);
      expect(modes(), [true]);
      await look(combat: true);
      services.settings.combatMode = false;
      await look(combat: true);
      expect(modes(), [true, false]);
    });

    test('телевизор остаётся со звуком, тем же видом и темой, а потом возвращает видео', () async {
      final tv = Room(isTv: true), host = tv.services.tvHost, settings = tv.services.settings;
      settings.combatMode = false;
      await host.obey({
        'do': 'open',
        'hand': 'телефон',
        'video': video('a').toMap(),
        'at': 5000,
        'next': const <Object?>[],
        'mode': {'combat': true, 'words': 'flight', 'matrix': true},
      });
      expect((settings.combatMode, settings.transcriptStyle), (true, TranscriptStyle.flight));
      expect(settings.appearance, Appearance.matrix);
      final told = TvNews.read((await host.obey({'do': 'look', 'hand': 'телефон'}))!)!;
      expect(
        told.mode,
        allOf(containsPair('words', 'flight'), containsPair('combat', true), containsPair('matrix', true)),
      );
      await host.obey({'do': 'mode', 'hand': 'телефон', 'combat': false, 'words': 'flight', 'matrix': false});
      expect((settings.combatMode, settings.appearance), (false, null));
    });

    test('вид сменили пультом: телефон берёт его себе, а кнопка телефона снова главная', () async {
      final phone = Room(), tv = Room(isTv: true), paper = PaperTv();
      final ours = phone.services.settings..combatMode = true, there = tv.services.settings..combatMode = true;
      final effects = tv.services.tvHost.effects;
      Future<void> look() async {
        paper.news = TvNews(video: video('a'), isPlaying: true, mode: {...TvMode.of(there), 'turns': effects.turns});
        phone.services.tv.wakeUp();
        await pumpEventQueue();
      }

      await phone.services.tv.connect(paper.tell);
      addTearDown(() => phone.services.tv.disconnect(stops: false));
      unawaited(phone.services.playback.open(video('a')));
      await until(() => paper.orders.any((one) => one['do'] == 'open'));
      await look();
      expect(effects.turn(-1), ScopeStyle.values.last.title);
      await look();
      expect((ours.scopeOnTv, ours.scopeStyle), (true, ScopeStyle.values.last));
      expect(paper.orders.where((one) => one['do'] == 'mode'), isEmpty);
      ours.pick(words: TranscriptStyle.sea, isScope: false);
      await look();
      final order = paper.orders.lastWhere((one) => one['do'] == 'mode');
      expect((order['isScope'], order['words']), (false, 'sea'));
      await tv.services.tvHost.obey({...order, 'hand': 'телефон'});
      expect((there.scopeOnTv, there.transcriptStyle, there.combatMode), (false, TranscriptStyle.sea, true));
      // Полный круг пультом возвращает к тому же виду.
      for (final _ in TvEffects.all) {
        effects.turn(1);
      }
      expect((there.scopeOnTv, there.transcriptStyle), (false, TranscriptStyle.sea));
    });

    test('ролик на телевизоре открывается один раз: режим только прячет картинку', () async {
      var asked = 0, now = const PlayerState();
      final one = OneStream((id, {audioOnly = false, lightest = false, excluded = const {}}) async {
        expect(audioOnly, isFalse, reason: 'поток сразу берётся с картинкой');
        return PlayableSource(
          info: TvPlayer(FakePlayer()).sourceOf(id).info,
          url: Uri.parse('https://a.org/$id/${++asked}'),
          agent: '',
          isHls: true,
        );
      }, () => now);
      final first = await one.resolve('a', audioOnly: true);
      expect((first.isBlind, first.isSame), (true, false));
      now = const PlayerState(videoId: 'a', isPlaying: true, position: Duration(seconds: 36));
      final shown = await one.resolve('a'), hidden = await one.resolve('a', audioOnly: true);
      expect((shown.isBlind, shown.isSame, shown.url), (false, true, first.url));
      expect((hidden.isBlind, hidden.isSame, asked), (true, true, 1));
      // Поток оборвался, кончился или ролик другой: нужен новый адрес.
      now = const PlayerState(videoId: 'a', position: Duration(seconds: 36), error: 'обрыв');
      expect((await one.resolve('a')).isSame, isFalse);
      now = const PlayerState(videoId: 'a', position: Duration(seconds: 36), isEnded: true);
      expect((await one.resolve('a')).isSame, isFalse);
      expect((await one.resolve('b')).isSame, isFalse);
      expect(asked, 4);
    });

    test('фильм остаётся тем же, отключается только картинка', () async {
      final services = Room().services;
      final film = (await services.cinema.keep({'uri': 'file:///tmp/a.mkv', 'name': 'a.mkv', 'size': 5})).video;
      final seen = services.cinema.source(film.id), blind = services.cinema.source(film.id, isBlind: true);
      expect((seen.isBlind, blind.isBlind, blind.url), (false, true, seen.url));
    });
  });

  group('текст с телефона', () {
    test('доезжает без потерь', () {
      final again = TvMode.unpack(TvMode.pack(_cues));
      expect(
        [for (final one in again) (one.start, one.end, one.shownAt, one.text)],
        [for (final one in _cues) (one.start, one.end, one.shownAt, one.text)],
      );
      expect(again.first.wordStarts, isNull);
      expect(again.last.wordStarts, _cues.last.wordStarts);
      expect(TvMode.unpack([1, 'два', []]), isEmpty);
      expect(TvMode.unpack(null), isEmpty);
    });

    test('телевизор ждёт его недолго, а потом спрашивает сам', () async {
      final words = TvWords(patience: const Duration(milliseconds: 20));
      final early = words.of('a');
      words.take('a', _cues);
      expect(await early, _cues);
      expect(await words.of('a'), _cues);
      words.take('a', const []);
      expect(await words.of('a'), isEmpty, reason: 'пустой ответ тоже ответ');
      expect(await words.of('b'), isNull);
    });

    test('по просьбе телефона попадает в стенограмму телевизора', () async {
      final tv = Room(isTv: true);
      await tv.services.tvHost.obey({'do': 'words', 'hand': 'телефон', 'id': 'a', 'cues': TvMode.pack(_cues)});
      expect((await tv.services.tvHost.words.of('a'))!.first.text, 'Привет, мир');
    });
  });

  testWidgets('в боевом режиме во весь экран телевизора бежит стенограмма без кнопок', (tester) async {
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final tv = Room(isTv: true);
    tv.services.settings.combatMode = true;
    tv.services.playback.current = video('a');
    tv.services.tvHost.words.take('a', _cues);
    await tester.pumpWidget(AxrTubeApp(services: tv.services));
    tv.say('a', 2);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(TvStage), findsOneWidget);
    expect(tester.getSize(find.byType(TvStage)), const Size(960, 540));
    expect(tester.takeException(), isNull);
    tv.services.settings.combatMode = false;
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(TvStage), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 31));
  });
}
