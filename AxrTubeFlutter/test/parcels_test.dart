import 'package:axrtube/app/services.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/parcels/parcel.dart';
import 'package:axrtube/parcels/parcels_screen.dart';
import 'package:axrtube/parcels/start_parcels.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';
import 'shots.dart';

void main() {
  setUpAll(loadFonts);
  final folder = temporaryFolder();
  tearDownAll(() => folder.deleteSync(recursive: true));

  const channel = MethodChannel('axrtube/parcels'), news = EventChannel('axrtube/parcels/news');

  Map<String, Object?> state({
    List<String> tray = const [],
    String? path,
    String? question,
    List<Map<String, Object?>> parcels = const [],
  }) => {
    'peers': [
      {'id': 'mac', 'name': 'iMac'},
    ],
    'tray': tray,
    'path': ?path,
    'question': ?question,
    'parcels': parcels,
  };

  testWidgets('присланное другим приложением само открывает выбор устройства', (tester) async {
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final calls = <(String, Object?)>[];
    late MockStreamHandlerEventSink sink;
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async {
        calls.add((call.method, call.arguments));
        return null;
      })
      ..setMockStreamHandler(
        news,
        MockStreamHandler.inline(
          onListen: (_, events) {
            sink = events;
          },
        ),
      );
    addTearDown(() {
      messenger
        ..setMockMethodCallHandler(channel, null)
        ..setMockStreamHandler(news, null);
    });

    final services = Services(
      device: FakeDevice(folder)..secrets['refresh'] = 'r',
      player: FakePlayer(),
      client: fakeTube,
      folder: folder,
    );
    await services.account.restore();
    services.memory['accountKey'] = 'ключ';
    services.startParcels();
    await tester.pumpWidget(AxrTubeApp(services: services));
    await tester.pump(const Duration(milliseconds: 600));
    expect(calls.first, ('start', 'ключ'));

    sink.success(state(tray: ['Отпуск', 'море.jpg']));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ParcelsScreen), findsOneWidget);
    expect(find.text('Отпуск и ещё 1'), findsOneWidget);
    await shoot(tester, 'parcels-tray');
    await tester.tap(find.text('iMac'));
    expect(calls.last, ('send', 'mac'));

    Map<String, Object?> parcel(String id, String title, String stage, int done, {bool mine = true, String? problem}) =>
        {
          'id': id,
          'mine': mine,
          'peer': 'iMac',
          'title': title,
          'files': 1240,
          'size': 4200000000,
          'done': done,
          'stage': stage,
          'problem': ?problem,
        };
    List<Map<String, Object?>> parcels(int done) => [
      parcel('1', 'Отпуск', 'moving', done),
      parcel('2', 'Проект', 'waiting', 2100000000),
      parcel('3', 'Документы', 'done', 4200000000, mine: false),
      parcel('4', 'Фильмы', 'stuck', 0, problem: 'Не хватает места на принимающем устройстве'),
    ];
    sink.success(state(question: 'iMac', parcels: parcels(1000000000)));
    await tester.pump(const Duration(milliseconds: 50));
    expect(calls.last, ('chime', 'ask'));
    await tester.pump(const Duration(seconds: 6));
    expect(calls.where((call) => call == ('chime', 'ask')), hasLength(2), reason: 'повторяет, пока не ответят');
    await tester.tap(find.text('Принимать'));
    expect(calls.last, ('answer', true));
    expect(find.text('Прервано на 50 %, продолжу, когда iMac будет рядом'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh));
    expect(calls.last, ('retry', '4'));
    await tester.tap(find.text('Показать в папке'));
    expect(calls.last, ('show', '3'));
    expect(find.text('Открыть'), findsNothing, reason: 'папку открывать нечем, её показывают');
    await shoot(tester, 'parcels-list');
    sink.success({
      ...state(
        parcels: [
          parcel('1', 'Отпуск', 'done', 4200000000),
          {...parcel('5', 'Отчёт.pdf', 'done', 4200000000, mine: false), 'files': 1},
        ],
      ),
      'arrived': 'Отчёт.pdf',
    });
    await tester.pump(const Duration(milliseconds: 50));
    expect(calls.last, ('chime', 'done'));
    await tester.pump(const Duration(milliseconds: 300));
    await shoot(tester, 'parcels-got');
    await tester.tap(find.text('Показать'));
    expect(calls.last, ('show', '5'));
    await tester.tap(find.text('Открыть'));
    expect(calls.last, ('open', '5'));
    await tester.tap(find.text('Принятое'));
    expect(calls.last, ('folder', null));
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  test('слова о посылке', () {
    Parcel one(ParcelStage stage, {int done = 0, bool isMine = true}) =>
        Parcel(id: '', title: '', peer: 'iPhone', stage: stage, isMine: isMine, files: 3, size: 100000000, done: done);
    expect(one(ParcelStage.moving, done: 40000000).words(20000000), '40 МБ из 100 МБ · 20 МБ/с · осталось 0:03');
    expect(one(ParcelStage.moving).words(0), '0 байт из 100 МБ');
    expect(one(ParcelStage.done, isMine: false).words(0), 'Получено с iPhone · 3 файла, 100 МБ');
    expect(one(ParcelStage.waiting).words(0), 'Жду iPhone: откройте на нём AxrTube');
  });
}
