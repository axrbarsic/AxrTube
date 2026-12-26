import 'dart:convert';

import 'package:axrtube/account/device_sign_in.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const script =
    'x={clientId:"1-a.apps.googleusercontent.com",y:"тест"};clientId:"1-a.apps.googleusercontent.com",b:"key"';

(DeviceSignIn, List<Duration>) signIn(List<(int, Object)> tokens) {
  final pauses = <Duration>[];
  final client = MockClient((request) async {
    switch (request.url.path) {
      case '/tv':
        return http.Response('<script id="base-js" src="/s/base.js"></script>', 200);
      case '/s/base.js':
        return http.Response(script, 200, headers: {'content-type': 'text/plain; charset=utf-8'});
      case '/device/code':
        return http.Response(
          jsonEncode({
            'device_code': 'd',
            'user_code': 'AB-12',
            'verification_url': 'https://g.co/d',
            'expires_in': 900,
            'interval': 1,
          }),
          200,
        );
      default:
        final (status, body) = tokens.removeAt(0);
        return http.Response(jsonEncode(body), status);
    }
  });
  return (DeviceSignIn(client, pause: (time) async => pauses.add(time)), pauses);
}

void main() {
  const granted = {'access_token': 'a', 'refresh_token': 'r', 'expires_in': 3600};

  test('ждёт подтверждения, замедляется по просьбе и переживает сбой', () async {
    final (service, pauses) = signIn([
      (428, {'error': 'authorization_pending'}),
      (403, {'error': 'slow_down'}),
      (503, {}),
      (200, granted),
    ]);
    final code = await service.requestCode();
    expect(code.user, 'AB-12');
    final tokens = await service.waitForApproval(code);
    expect((tokens?.access, tokens?.refresh), ('a', 'r'));
    expect(pauses.map((time) => time.inSeconds), [1, 1, 6, 6]);
  });

  test('отказ и отмена заканчивают ожидание', () async {
    final (refused, _) = signIn([
      (403, {'error': 'access_denied'}),
    ]);
    final code = await refused.requestCode();
    await expectLater(refused.waitForApproval(code), throwsA(isA<SignInRequired>()));
    expect(await refused.waitForApproval(code, isCancelled: () => true), isNull);
  });

  test('продление сохраняет прежний ключ, отозванный вход называет прямо', () async {
    final (service, _) = signIn([
      (200, {'access_token': 'b', 'expires_in': 3600}),
      (400, {'error': 'invalid_grant'}),
    ]);
    expect((await service.renew('r')).refresh, 'r');
    await expectLater(service.renew('r'), throwsA(isA<SignInRequired>()));
  });

  test('страница телевизора не открылась: вход идёт с известной парой', () async {
    final sent = <String>[];
    final client = MockClient((request) async {
      if (request.method == 'GET') return http.Response('', 500);
      sent.add(request.bodyFields['client_id'] ?? '');
      return http.Response(jsonEncode(granted), 200);
    });
    expect((await DeviceSignIn(client).renew('r')).access, 'a');
    expect(sent.single, endsWith('.apps.googleusercontent.com'));
  });
}
