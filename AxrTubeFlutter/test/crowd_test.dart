import 'dart:io';

import 'package:axrtube/crowd/crowd.dart';
import 'package:axrtube/crowd/troupe.dart';
import 'package:axrtube/dub/voices.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

/// Телефон, который подходит.
class PaperCrowd implements CrowdLink {
  @override
  Future<bool> isHere() async => true;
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
  group('люди', () {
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

  group('первая проба', () {
    late Directory folder;

    setUp(() {
      folder = temporaryFolder();
      File('${folder.path}/crowd/model.gguf').createSync(recursive: true);
    });
    tearDown(() => folder.deleteSync(recursive: true));

    test('упали на первой пробе — сами больше не пробуем; справились — больше не сторожим', () async {
      final link = PaperCrowd();
      paperCrowd(folder, link).begin();
      final again = paperCrowd(folder, link);
      expect((again.isBroken, again.isFit), (true, false));
      again.forgive();
      expect(again.isFit, isTrue);
      again
        ..begin()
        ..prove()
        ..end()
        ..begin();
      expect(paperCrowd(folder, link).isBroken, isFalse, reason: 'этот телефон уже справлялся');
    });
  });
}
