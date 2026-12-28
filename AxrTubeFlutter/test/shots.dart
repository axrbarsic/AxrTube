import 'dart:io';
import 'dart:ui' as ui;

import 'package:axrtube/sense/screen_sense.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// С `SCREEN_SHOTS=папка` сохраняет вид экранов, шрифты берёт из самого Flutter.
Future<void> shoot(WidgetTester tester, String name) async {
  await settlePictures(tester);
  final view = ScreenSense.look()!;
  expect(view.oddities.map((odd) => '${odd.what} ${odd.where}'), isEmpty, reason: 'экран $name: ${view.title}');
  final folder = Platform.environment['SCREEN_SHOTS'];
  if (folder == null) return;
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(tester.binding.renderViews.first.paintBounds);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    File('$folder/$name.png').writeAsBytesSync(png.buffer.asUint8List());
  });
}
