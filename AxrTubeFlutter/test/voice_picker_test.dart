import 'dart:async';
import 'dart:io';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/dub/dub.dart';
import 'package:axrtube/dub/interpreter.dart';
import 'package:axrtube/dub/voice_pack.dart';
import 'package:axrtube/look/look.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/speech/voice_picker.dart';
import 'package:axrtube/stress/stress.dart';
import 'package:axrtube/dub/ears.dart';
import 'package:axrtube/talk/talk_desk.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'crowd_test.dart' show PaperCrowd, paperCrowd;
import 'dub_test.dart' show PaperVoice;
import 'ears_test.dart' show PaperEars;
import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'shots.dart';
import 'talk_test.dart' show PaperTalk;

/// Говорит, пока тест не разрешит закончить.
class SlowTalk extends PaperTalk {
  final gates = <Completer<bool>>[];
  int hushes = 0;

  @override
  Future<bool> say(String text, {required String language, required String folder, required int speaker}) {
    unawaited(super.say(text, language: language, folder: folder, speaker: speaker));
    gates.add(Completer());
    return gates.last.future;
  }

  @override
  Future<void> hush() async {
    hushes++;
    for (final gate in gates) {
      if (!gate.isCompleted) gate.complete(false);
    }
  }
}

void main() {
  setUpAll(loadFonts);
  late Directory folder;
  late SlowTalk link;
  late FakePlayer player;
  late Services services;

  setUp(() {
    folder = temporaryFolder();
    link = SlowTalk();
    player = FakePlayer();
    services = Services(device: FakeDevice(folder), player: player, client: fakeTube, folder: folder);
    final offline = MockClient((_) async => http.Response('', 404)), voice = PaperVoice();
    Future<String?> hash(String path) async => '';
    final pack = VoicePack(Directory('${folder.path}/voice'), offline, hash, files: const []);
    final interpreter = Interpreter(Directory('${folder.path}/words'), offline, voice, pause: Duration.zero);
    final crowd = paperCrowd(folder, PaperCrowd());
    final stress = Stress(Directory('${folder.path}/stress'), offline, hash, pause: Duration.zero);
    final ears = Ears(
      Directory('${folder.path}/ears'),
      offline,
      PaperEars(),
      hash,
      (_, {required isCancelled, required onPart}) async => null,
      pause: Duration.zero,
    );
    services
      ..dub = Dub(services.playback, services.transcripts, services.settings, voice, pack, onNotice: (_) {})
      ..talk = TalkDesk.open(
        Directory('${folder.path}/talk'),
        (ears: ears, interpreter: interpreter, voice: pack, stress: stress, crowd: crowd),
        favourite: () => services.settings.voice,
        guess: (_) async => null,
        onNotice: (_) {},
        onListen: () {},
        link: link,
      );
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      Scope(
        services: services,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: Look.light.theme,
          home: Scaffold(body: const SingleChildScrollView(child: VoicePicker())),
        ),
      ),
    );
    await tester.tap(find.text('Голос'));
    await tester.pumpAndSettle();
  }

  testWidgets('нажали на голос: он выбран и представился, другой его перебивает', (tester) async {
    await open(tester);
    await tester.tap(find.text('Женский, высокий'));
    await tester.pumpAndSettle();
    expect((services.settings.voice, link.said.single), (1, (VoicePicker.sample, 'ru', 1)));
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget);
    await shoot(tester, 'voice-picker');
    await tester.tap(find.text('Мужской, бас').last);
    await tester.pumpAndSettle();
    expect((services.settings.voice, link.said.last.$3), (9, 9));
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget, reason: 'прежний замолчал');
    link.gates.last.complete(true);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.graphic_eq), findsNothing);
    await tester.tap(find.text('Мужской, бас').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Мужской, бас').last);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.graphic_eq), findsNothing, reason: 'второе нажатие останавливает');
    await tester.pumpWidget(const SizedBox());
    expect(link.rests, 1, reason: 'память голоса свободна');
  });

  testWidgets('ролик на время пробы замолкает и потом идёт дальше', (tester) async {
    services.playback.current = video('a');
    await open(tester);
    player.say(const PlayerState(videoId: 'a', isPlaying: true));
    await tester.tap(find.text('Женский, ровный'));
    await tester.pumpAndSettle();
    expect(player.toggles, 1);
    player.say(const PlayerState(videoId: 'a'));
    link.gates.single.complete(true);
    await tester.pumpAndSettle();
    expect(player.toggles, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
