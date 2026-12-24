import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:axrtube/app/services.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/player/player.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

const _titles = [
  'Как устроен синтезатор: от генератора до фильтра',
  'Ночной джаз для работы',
  'Большой разговор о космосе с астрофизиком',
  'Почему море солёное',
  'История одного моста',
  'Как варят сыр в горах',
];

/// YouTube на столе: отвечает карточками, плеером и субтитрами.
final _tube = MockClient((request) async {
  http.Response json(Object body) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
  Object card(int index) => {
    'videoRenderer': {
      'videoId': 'video00000$index',
      'title': {'simpleText': _titles[index]},
      'ownerText': {
        'runs': [
          {
            'text': 'Канал ${index + 1}',
            'navigationEndpoint': {
              'browseEndpoint': {'browseId': 'UC$index'},
            },
          },
        ],
      },
      'lengthText': {'simpleText': '${index + 9}:0$index'},
      'viewCountText': {'simpleText': '${index + 1}2 345 просмотров'},
      'publishedTimeText': {'simpleText': '${index + 5} дней назад'},
    },
  };
  switch (request.url.path) {
    case '/youtubei/v1/browse' || '/youtubei/v1/search':
      return json({
        'header': {
          'c4TabbedHeaderRenderer': {
            'title': 'Канал 2',
            'subscriberCountText': {'simpleText': '1,2 млн подписчиков'},
          },
        },
        'contents': [for (var index = 0; index < _titles.length; index++) card(index)],
      });
    case '/youtubei/v1/player':
      final id = jsonDecode(request.body)['videoId'];
      return json({
        'playabilityStatus': {'status': 'OK'},
        'videoDetails': {'videoId': id, 'title': _titles[1], 'author': 'Канал 2', 'lengthSeconds': '600'},
        'streamingData': {
          'adaptiveFormats': [
            {'itag': 140, 'mimeType': 'audio/mp4', 'bitrate': 1, 'url': 'https://media.test/a?mime=audio/mp4&clen=9'},
          ],
        },
        'captions': {
          'playerCaptionsTracklistRenderer': {
            'captionTracks': [
              {'baseUrl': 'https://www.youtube.com/captions', 'languageCode': 'ru'},
            ],
          },
        },
      });
    case '/captions':
      String time(int second) => '00:${'${second ~/ 60}'.padLeft(2, '0')}:${'${second % 60}'.padLeft(2, '0')}.000';
      return http.Response.bytes(
        utf8.encode(
          'WEBVTT\n\n${[for (var line = 0; line < 60; line++) '${time(line * 4)} --> ${time(line * 4 + 4)}\nРеплика номер $line о том, как звучит ночь'].join('\n\n')}',
        ),
        200,
      );
    case '/complete/search':
      return http.Response.bytes(utf8.encode('f(["дж",[["джаз"],["джазовая гитара"]]])'), 200);
  }
  return http.Response('', 206);
});

/// С `SCREEN_SHOTS=папка` сохраняет вид экранов, шрифты берёт из самого Flutter.
Future<void> _shoot(WidgetTester tester, String name) async {
  final folder = Platform.environment['SCREEN_SHOTS'];
  if (folder == null) return;
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(tester.binding.renderViews.first.paintBounds);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    File('$folder/$name.png').writeAsBytesSync(png.buffer.asUint8List());
  });
}

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null || !Platform.environment.containsKey('SCREEN_SHOTS')) return;
  for (final (family, files) in [
    ('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']),
    ('MaterialIcons', ['MaterialIcons-Regular.otf']),
  ]) {
    final loader = FontLoader(family);
    for (final file in files) {
      final bytes = File('$root/bin/cache/artifacts/material_fonts/$file').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

void main() {
  late Directory folder;
  late FakePlayer player;
  late FakeDevice device;
  late Services services;
  setUpAll(_loadFonts);
  setUp(() {
    folder = temporaryFolder();
    (player, device) = (FakePlayer(), FakeDevice(folder));
    services = Services(device: device, player: player, client: _tube, folder: folder);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AxrTubeApp(services: services));
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Поиск'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'дж');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('джаз'));
    await tester.pumpAndSettle();
  }

  PlayerState at(int second) => PlayerState(
    videoId: 'video000001',
    isPlaying: false,
    position: Duration(seconds: second),
    buffered: Duration(seconds: second + 200),
    duration: const Duration(minutes: 10),
  );

  testWidgets('без входа Главная предлагает войти', (tester) async {
    await start(tester);
    expect(find.text('Войти'), findsOneWidget);
    await _shoot(tester, 'home');
  });

  testWidgets('поиск: подсказка, карточки одной высоты, плеер, очередь из списка', (tester) async {
    await start(tester);
    await search(tester);
    expect(find.text(_titles[1]), findsOneWidget);
    await _shoot(tester, 'search');
    await tester.tap(find.text(_titles[1]));
    await tester.pumpAndSettle();
    expect(player.opened, ['video000001']);
    expect(services.playback.queue.length, _titles.length);
    player.say(at(130));
    await tester.pumpAndSettle();
    expect(find.text('2:10'), findsOneWidget);
    await _shoot(tester, 'player');
    await tester.tap(find.byTooltip('Очередь'));
    await tester.pumpAndSettle();
    await _shoot(tester, 'queue');
    await tester.tap(find.byTooltip('Свернуть'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Свернуть'), findsNothing);
  });

  testWidgets('стенограмма идёт за голосом, прыгает при перемотке и сама перематывает', (tester) async {
    await start(tester);
    await search(tester);
    await tester.tap(find.text(_titles[1]));
    await tester.pumpAndSettle();
    player.say(at(5));
    await tester.tap(find.byTooltip('Стенограмма'));
    await tester.pumpAndSettle();
    expect(find.textContaining('номер 1 о'), findsOneWidget);
    player.say(at(130));
    await tester.pumpAndSettle();
    expect(find.textContaining('номер 32 о'), findsOneWidget);
    await _shoot(tester, 'transcript');
    await tester.tap(find.textContaining('номер 33 о'));
    expect(player.seeks, [const Duration(seconds: 132)]);
  });

  testWidgets('свайп влево ставит в закачку, «Скачанное» показывает очередь', (tester) async {
    await start(tester);
    await search(tester);
    device.free = 0;
    await tester.fling(find.text(_titles[2]), const Offset(-500, 0), 1500);
    await tester.pumpAndSettle();
    expect(device.awake, isNotEmpty);
    expect(services.library.problems.keys, ['video000002']);
    expect(find.textContaining('Мало места'), findsOneWidget);
  });

  testWidgets('ссылка из другого приложения открывает один плеер', (tester) async {
    await start(tester);
    device.sharing
      ..add('Смотри https://youtu.be/video000001?si=x')
      ..add('https://youtu.be/video000003');
    await tester.pumpAndSettle();
    expect(player.opened.last, 'video000003');
    expect(find.byTooltip('Свернуть', skipOffstage: false), findsOneWidget);
    await tester.tap(find.byTooltip('Свернуть'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Закрыть'), findsOneWidget);
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();
    expect((player.stops, find.byTooltip('Закрыть').evaluate().length), (1, 0));
  });

  testWidgets('канал открывается из плеера, вкладка его закрывает', (tester) async {
    await start(tester);
    await search(tester);
    await tester.tap(find.text(_titles[1]));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Канал 2 ›'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Свернуть'), findsNothing);
    expect(find.text('1,2 млн подписчиков'), findsOneWidget);
    expect(find.byTooltip('Закрыть'), findsOneWidget);
    await tester.tap(find.text('Главная'));
    await tester.pumpAndSettle();
    expect(find.text('1,2 млн подписчиков'), findsNothing);
  });

  testWidgets('окошко с видео разрешено, только пока видео играет', (tester) async {
    services.memory['picture'] = true;
    await start(tester);
    await search(tester);
    await tester.tap(find.text(_titles[1]));
    await tester.pumpAndSettle();
    const picture = (texture: 1, aspect: 1.5);
    player
      ..say(const PlayerState(videoId: 'video000001', isPlaying: true, picture: picture))
      ..say(const PlayerState(videoId: 'video000001', picture: picture));
    expect(device.allowed, [1.5, null]);
    device.floats.add(true);
    await tester.pump();
    expect(find.byTooltip('Свернуть'), findsNothing);
    expect(find.byType(Texture), findsOneWidget);
    device.floats.add(false);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Свернуть'), findsOneWidget);
  });

  testWidgets('вкладки «Скачанное» и «Вы» открываются', (tester) async {
    await start(tester);
    await tester.tap(find.text('Скачанное'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Проведите по ролику влево'), findsOneWidget);
    await tester.tap(find.text('Вы'));
    await tester.pumpAndSettle();
    expect(find.text('Войти в аккаунт'), findsOneWidget);
    await tester.tap(find.text('Счётчик кадров в плеере'));
    await tester.pumpAndSettle();
    expect(services.memory['frames'], isTrue);
  });
}
