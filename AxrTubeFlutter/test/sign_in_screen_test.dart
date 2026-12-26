import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:axrtube/account/sign_in_screen.dart';
import 'package:axrtube/app/services.dart';
import 'package:axrtube/look/qr_code.dart';
import 'package:axrtube/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';

/// Google выдаёт код и ждёт подтверждения, остальное отвечает поддельный YouTube.
class _Google extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final (status, answer) = switch (request.url.path) {
      '/device/code' => (
        200,
        {
          'device_code': 'd',
          'user_code': 'ABC-DEF-GHI',
          'verification_url': 'https://www.google.com/device',
          'expires_in': 1800,
        },
      ),
      '/token' => (428, {'error': 'authorization_pending'}),
      '/tv' => (200, const <String, Object>{}),
      _ => (0, const <String, Object>{}),
    };
    if (status == 0) return fakeTube.send(request);
    return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(answer))), status);
  }
}

void main() {
  setUpAll(loadFonts);

  testWidgets('экран входа: страница, QR-код, код и срок', (tester) async {
    final folder = temporaryFolder();
    addTearDown(() => folder.deleteSync(recursive: true));
    final google = _Google();
    final services = Services(device: FakeDevice(folder), player: FakePlayer(), client: google, folder: folder);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AxrTubeApp(services: services));
    await tester.pumpAndSettle();
    services.pages.open(const SignInScreen());
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('ABC-DEF-GHI'), findsOneWidget);
    expect(find.byType(QrView), findsOneWidget);
    expect(find.textContaining('Код действует ещё 29:'), findsOneWidget);
    if (Platform.environment['SCREEN_SHOTS'] case final shots?) {
      await tester.runAsync(() async {
        final view = tester.binding.renderViews.first;
        final image = await (view.debugLayer! as OffsetLayer).toImage(view.paintBounds);
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        File('$shots/sign_in.png').writeAsBytesSync(png.buffer.asUint8List());
      });
    }
    // Экран закрыли: ожидание ответа Google прекращается.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
}
