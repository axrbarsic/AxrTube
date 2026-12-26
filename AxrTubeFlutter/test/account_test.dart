import 'dart:convert';

import 'package:axrtube/account/account.dart';
import 'package:axrtube/account/device_sign_in.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:axrtube/youtube/retry.dart';
import 'package:flutter_test/flutter_test.dart' hide Retry;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

/// Google, который отвечает на вопросы о ключе по очереди.
(Account, FakeDevice, List<int>) account(List<(int, Map<String, Object>)> answers) {
  final asked = [0], device = FakeDevice();
  final client = MockClient((request) async {
    switch (request.url.path) {
      case '/tv':
        return http.Response('<script id="base-js" src="/s.js"></script>', 200);
      case '/s.js':
        return http.Response('clientId:"1-a.apps.googleusercontent.com",b:"key"', 200);
      case '/device/code':
        return http.Response(
          jsonEncode({'device_code': 'd', 'user_code': 'AB', 'verification_url': 'https://g.co/d'}),
          200,
        );
      default:
        asked[0]++;
        final (status, body) = answers.removeAt(0);
        if (status == 0) throw http.ClientException('Failed host lookup', request.url);
        return http.Response(jsonEncode(body), status);
    }
  });
  return (Account(DeviceSignIn(client, pause: (_) async {}), device), device, asked);
}

void main() {
  const granted = (200, {'access_token': 'a', 'refresh_token': 'r', 'expires_in': 3600});

  test('вход сохраняет ключ, выход его стирает', () async {
    final (account_, device, _) = account([granted]);
    await account_.signIn();
    expect((account_.isSignedIn, account_.code, await account_.token()), (true, null, 'a'));
    expect(device.secrets, {'refresh': 'r'});
    await account_.signOut();
    expect((account_.isSignedIn, await account_.token(), device.secrets.isEmpty), (false, null, true));
  });

  test('истёкший код меняется на новый сам, код уже вписан в адрес страницы', () async {
    final (account_, _, _) = account([
      (400, {'error': 'expired_token'}),
      granted,
    ]);
    final pages = <Uri>[];
    account_.addListener(() {
      if (account_.code case final code?) pages.add(code.page);
    });
    await account_.signIn();
    expect((account_.isSignedIn, account_.problem, pages.length), (true, null, 2));
    expect(pages.first.queryParameters['user_code'], 'AB');
  });

  test('пока код вводят в браузере, сеть может пропадать', () async {
    final (account_, device, asked) = account([
      (0, {}),
      (400, {'error': 'authorization_pending'}),
      (0, {}),
      granted,
    ]);
    await account_.signIn();
    expect((account_.isSignedIn, account_.problem, asked.single), (true, null, 4));
    expect(device.secrets, {'refresh': 'r'});
  });

  test('обрыв связи на экране назван словами', () {
    expect(reasonOf(http.ClientException('Failed host lookup')), startsWith('Нет связи'));
    expect(reasonOf(const SignInRequired('Вход отклонён')), 'Вход отклонён');
  });

  test('после перезапуска ключ продлевается один раз на все запросы', () async {
    final (account_, device, asked) = account([
      (200, {'access_token': 'b', 'expires_in': 3600}),
    ]);
    device.secrets['refresh'] = 'r';
    await account_.restore();
    expect(await Future.wait([account_.token(), account_.token(), account_.token()]), ['b', 'b', 'b']);
    expect(asked, [1]);
  });

  test('отозванный вход выходит из аккаунта, сбой сервера — нет', () async {
    Retry.pause = Duration.zero;
    final (account_, device, _) = account([
      (503, {}),
      (503, {}), // продление пробует дважды
      (400, {'error': 'invalid_grant'}),
    ]);
    device.secrets['refresh'] = 'r';
    await account_.restore();
    await expectLater(account_.token(), throwsA(isA<HttpFailure>()));
    expect(account_.isSignedIn, isTrue);
    await expectLater(account_.token(), throwsA(isA<SignInRequired>()));
    expect((account_.isSignedIn, device.secrets.isEmpty), (false, true));
  });

  test('закрытый экран с кодом прерывает ожидание', () async {
    final (account_, device, _) = account([granted]);
    account_.addListener(() {
      if (account_.code != null) account_.cancelSignIn();
    });
    await account_.signIn();
    expect((account_.isSignedIn, account_.code, device.secrets.isEmpty), (false, null, true));
  });
}
