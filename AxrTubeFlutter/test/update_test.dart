import 'dart:convert';
import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/look/look.dart';
import 'package:axrtube/update/app_update.dart';
import 'package:axrtube/update/update_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

/// Страница выпусков: что лежит в latest.json и сам файл.
class _Page {
  _Page(this.version);

  String version, sum = 'a' * 64;
  int status = 200;
  final bytes = List.filled(5000, 7), asked = <String>[], installed = <String>[];
  final folder = temporaryFolder();
  late final memory = SavedMap(File('${folder.path}/settings.json'));

  late final update = AppUpdate(
    Directory('${folder.path}/update'),
    MockClient((request) async {
      asked.add(request.url.path);
      if (status != 200) return http.Response('', status);
      if (request.url.path.endsWith('.apk')) return http.Response.bytes(bytes, 200);
      final about = {
        'version': version,
        'size': bytes.length,
        'sha256': sum,
        'notes': ['Кнопка «Обновить»'],
      };
      return http.Response.bytes(utf8.encode(jsonEncode(about)), 200);
    }),
    (path) async => 'a' * 64,
    (path) async => installed.add(path),
    memory,
    current: '0.6.2',
  );
}

void main() {
  test('номера сравниваются по частям, а не по буквам', () {
    expect(AppUpdate.isNewer('0.6.10', '0.6.9'), isTrue);
    expect(AppUpdate.isNewer('1.0.0', '0.99.99'), isTrue);
    expect(AppUpdate.isNewer('0.6.2', '0.6.2'), isFalse);
    expect(AppUpdate.isNewer('0.6.1', '0.6.2'), isFalse);
    expect(AppUpdate.isNewer('0.7', '0.6.2'), isFalse);
  });

  test('подозрительное описание версии не принимается', () {
    String about(Object version, {String sum = ''}) =>
        jsonEncode({'version': version, 'size': 5, 'sha256': sum.padRight(64, 'a')});
    expect(AppUpdate.read(about('0.6.3')).version, '0.6.3');
    expect(() => AppUpdate.read(about('../../x')), throwsFormatException);
    expect(() => AppUpdate.read(about('0.6.3', sum: 'b' * 65)), throwsFormatException);
    expect(() => AppUpdate.read('<html>'), throwsFormatException);
  });

  test('новая версия качается из своего выпуска и уходит на установку', () async {
    final page = _Page('0.6.3'), update = page.update;
    await update.check();
    expect(update.release?.version, '0.6.3');
    await update.update();
    expect(page.asked.last, '/axrbarsic/AxrTube/releases/download/android-0.6.3/AxrTube.apk');
    expect(page.installed.single, endsWith('/update/0.6.3/AxrTube.apk'));
    expect(File(page.installed.single).lengthSync(), 5000);
    // Передумал в окне системы и нажал снова: второй раз не качаем.
    final asked = page.asked.length;
    await update.update();
    expect((page.asked.length, page.installed.length), (asked, 2));
  });

  test('повреждённый файл не ставится', () async {
    final page = _Page('0.6.3')..sum = 'c' * 64;
    await page.update.check();
    await page.update.update();
    expect(page.installed, isEmpty);
    expect(page.update.stage, UpdateStage.failed);
    expect(page.update.problem, contains('повреждённым'));
  });

  test('о версии напоминает один раз, а сама спрашивает не чаще раза в шесть часов', () async {
    final page = _Page('0.6.3'), update = page.update;
    await update.check();
    await update.check();
    expect(page.asked, hasLength(1));
    expect(update.takeNews()?.version, '0.6.3');
    expect(update.takeNews(), isNull);
  });

  test('сбой сети молчит, пока не спросили', () async {
    final page = _Page('0.6.3')..status = 500, update = page.update;
    await update.check();
    expect((update.stage, update.problem), (UpdateStage.idle, null));
    await update.check(isAsked: true);
    expect(update.stage, UpdateStage.failed);
    expect(update.problem, contains('интернет'));
  });

  test('файлы поставленных версий убираются', () {
    final page = _Page('0.6.3');
    final old = Directory('${page.folder.path}/update/0.6.2')..createSync(recursive: true);
    final next = Directory('${page.folder.path}/update/0.6.3')..createSync(recursive: true);
    page.update;
    expect((old.existsSync(), next.existsSync()), (false, true));
  });

  testWidgets('карточка есть, только когда есть что ставить', (tester) async {
    final page = _Page('0.6.3'), update = page.update;
    await tester.pumpWidget(
      MaterialApp(
        theme: Look.light.theme,
        home: Scaffold(body: Column(children: [UpdateCard(update), UpdateRow(update)])),
      ),
    );
    expect(find.byType(FilledButton), findsNothing);
    expect(find.text('Проверить'), findsOneWidget);
    await tester.runAsync(update.check);
    await tester.pump();
    expect(find.text('Вышла версия 0.6.3'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byType(FilledButton));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(page.installed, hasLength(1));
  });
}
