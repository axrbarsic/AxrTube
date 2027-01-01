import 'dart:async';
import 'dart:io';

import 'package:axrtube/crowd/crowd.dart';
import 'package:axrtube/crowd/room.dart';
import 'package:axrtube/crowd/troupe.dart';
import 'package:axrtube/dub/dub_cast.dart';
import 'package:axrtube/dub/phrases.dart';
import 'package:axrtube/dub/voices.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'dub_test.dart' show PaperVoice, settle;
import 'fakes.dart';

/// Слушает то, что ему написали.
class PaperCrowd implements CrowdLink {
  PaperCrowd([this.news = const []]);

  List<(String, int)> news;
  bool isWhole = true;
  int stops = 0, heard = 0;
  Completer<void>? gate;
  late void Function(String id, String lines, Duration place) say;

  @override
  Future<bool> isHere() async => true;
  @override
  Future<bool> hear(String id, String path, String model) async {
    heard++;
    for (final (lines, seconds) in news) {
      say(id, lines, Duration(seconds: seconds));
      await settle();
    }
    await gate?.future;
    return isWhole;
  }

  @override
  Future<void> stop() async => stops++;
  @override
  set onNews(void Function(String id, String lines, Duration place) listener) => say = listener;
}

Crowd paperCrowd(Directory folder, PaperCrowd link) => Crowd(
  Directory('${folder.path}/crowd'),
  MockClient((_) async => http.Response('', 404)),
  link,
  (path) async => '',
  files: const [('model.gguf', 3, '3')],
  pause: Duration.zero,
)..isHere = true;

void main() {
  Duration at(num seconds) => Duration(milliseconds: (seconds * 1000).round());

  group('люди', () {
    test('поздние отрезки переписываются, говорит тот, кого больше', () {
      final room = Room()..read('keep\t0\nturn\t0\t0\t4000\nturn\t1\t4000\t6000\nvoice\t0\t110\nмусор\n');
      expect(room.speaker(at(3), at(4.5)), 0);
      expect(room.speaker(at(3.9), at(6)), 1);
      expect(room.speaker(at(7), at(8)), isNull);
      room.read('keep\t1\nturn\t2\t4000\t9000\nvoice\t2\t220');
      expect((room.speaker(at(4), at(6)), room.heightOf(2)), (2, 220));
      expect(room.people, {0, 2});
    });

    test('мужчинам мужские голоса, женщинам женские, одинаковых нет', () {
      final troupe = Troupe(5),
          voices = [
            for (final (who, height) in [110, 220, 95, 205].indexed) troupe.voiceOf(who, height),
          ];
      expect(voices.first, 5, reason: 'выбранный человеком голос достаётся первому подходящему');
      expect([for (final voice in voices) Voices.isWoman(voice)], [false, true, false, true]);
      expect(voices.toSet(), hasLength(4));
      expect(troupe.voiceOf(1, 120), voices[1], reason: 'голос человека больше не меняется');
    });

    test('пол не сразу понятен: голос уточняется один раз', () {
      final troupe = Troupe(5);
      expect(troupe.voiceOf(0, null), 5);
      expect(Voices.isWoman(troupe.voiceOf(0, 230)), isTrue);
    });

    test('людей больше, чем голосов: голоса повторяются, но пол верный', () {
      final troupe = Troupe(5);
      for (var who = 0; who < 8; who++) {
        expect(Voices.isWoman(troupe.voiceOf(who, 120)), isFalse);
      }
    });
  });

  group('голос каждому', () {
    late Directory folder;
    late PaperVoice voice;
    final sound = File('звук');
    List<Phrase> phrases(int count) => [
      for (var index = 0; index < count; index++) (start: at(index * 5), end: at(index * 5 + 5), text: 'фраза'),
    ];

    setUp(() {
      folder = temporaryFolder();
      File('${folder.path}/crowd/model.gguf').createSync(recursive: true);
      voice = PaperVoice();
    });
    tearDown(() => folder.deleteSync(recursive: true));

    test('голоса приходят по мере прослушивания, пока место ещё неточное — ждём', () async {
      final link = PaperCrowd([('turn\t0\t0\t5000\nvoice\t0\t110', 10), ('turn\t1\t5000\t10000\nvoice\t1\t220', 21)])
        ..gate = Completer();
      final cast = DubCast('ролик', paperCrowd(folder, link), voice, 5)
        ..more(phrases(3))
        ..begin();
      final work = cast.run(sound);
      await settle();
      await settle();
      expect(voice.voices.keys, [0, 1], reason: 'последние 11 секунд ещё могут измениться');
      expect((voice.voices[0], Voices.isWoman(voice.voices[1]!)), (5, true));
      expect(voice.wholes.last, isFalse);
      link.gate!.complete();
      await work;
      expect(voice.voices[2], voice.voices[1], reason: 'никого не слышно — продолжает прежний');
      expect(voice.wholes.last, isTrue);
    });

    test('новости до начала голоса не теряются, звука нет — говорит общий голос', () async {
      final crowd = paperCrowd(folder, PaperCrowd([('turn\t0\t0\t5000\nvoice\t0\t110', 99)]));
      final cast = DubCast('ролик', crowd, voice, 5)..more(phrases(1));
      await cast.run(sound);
      expect(voice.voices, isEmpty);
      cast.begin();
      expect(voice.voices, {0: 5});
      final silent = DubCast('другой', crowd, voice, 5)..begin();
      expect(voice.wholes.last, isFalse);
      await silent.run(null);
      expect(voice.wholes.last, isTrue);
    });

    test('тот же ролик второй раз не слушаем', () async {
      final link = PaperCrowd([('turn\t0\t0\t5000\nvoice\t0\t110', 99)]), crowd = paperCrowd(folder, link);
      for (var time = 0; time < 2; time++) {
        await (DubCast('ролик', crowd, voice, 5)..more(phrases(1))).run(sound);
      }
      expect(link.heard, 1);
      expect(crowd.roomOf('ролик')?.people, {0});
    });

    test('упали на первой пробе — сами больше не пробуем; справились — больше не сторожим', () async {
      final link = PaperCrowd([('turn\t0\t0\t5000', 9)]);
      paperCrowd(folder, link).begin();
      final again = paperCrowd(folder, link);
      expect((again.isBroken, again.isFit), (true, false));
      again.forgive();
      expect(again.isFit, isTrue);
      await again.hear('ролик', sound, (_, _) {});
      again.begin();
      expect(paperCrowd(folder, link).isBroken, isFalse, reason: 'этот телефон уже справлялся');
    });
  });
}
