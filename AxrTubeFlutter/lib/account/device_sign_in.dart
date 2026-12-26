import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/json.dart';
import '../youtube/errors.dart';

/// Пара «идентификатор + ключ» ТВ-версии YouTube: общая для всех, лежит в скрипте youtube.com/tv.
typedef TvKeys = ({String id, String secret});

typedef DeviceCode = ({String device, String user, Uri page, Duration interval, DateTime expires});

/// Код истёк раньше, чем его подтвердили: нужен новый, это не отказ.
class CodeExpired implements Exception {
  const CodeExpired();
}

typedef Tokens = ({String access, String? refresh, DateTime expires});

/// Вход «как на телевизоре» (RFC 8628): приложение показывает код, человек вводит его на сайте Google.
class DeviceSignIn {
  DeviceSignIn(this._http, {this.pause = Future<void>.delayed});

  static final _tv = Uri.parse('https://www.youtube.com/tv');
  static const _television =
      'Mozilla/5.0 (SMART-TV; Linux; Tizen 5.0) AppleWebKit/537.36 '
      '(KHTML, like Gecko) SamsungBrowser/2.1 Chrome/56.0.2924.0 TV Safari/537.36';
  static const _scope =
      'openid http://gdata.youtube.com https://www.googleapis.com/auth/youtube-paid-content '
      'https://www.googleapis.com/auth/youtube';

  static const _patience = Duration(seconds: 15);

  /// Пара общая для всех телевизоров и открыто лежит в скрипте страницы.
  static const TvKeys _known = (
    id: '861556708454-d6dlm3lh05idd8npek18k6be8ba3oc68.apps.googleusercontent.com',
    secret: 'SboVhoG9s0rNafixCSGGKXAT', // gitleaks:allow
  );

  final http.Client _http;
  final Future<void> Function(Duration) pause;
  TvKeys? _keys;
  Completer<void> _back = Completer();

  /// Человек вернулся в приложение: спросить Google сразу, не дожидаясь конца паузы.
  void hurry() {
    if (!_back.isCompleted) _back.complete();
  }

  Future<DeviceCode> requestCode() async {
    final keys = await _tvKeys();
    final (_, answer) = await _post('device/code', {'client_id': keys.id, 'scope': _scope});
    final device = answer['device_code'].string, user = answer['user_code'].string;
    final page = answer['verification_url'].link;
    if (device == null || user == null || page == null) throw const BadAnswer();
    return (
      device: device,
      user: user,
      // С кодом в адресе вводить его на странице не придётся.
      page: page.replace(queryParameters: {...page.queryParameters, 'user_code': user}),
      interval: Duration(seconds: answer['interval'].integer ?? 5),
      expires: DateTime.now().add(Duration(seconds: answer['expires_in'].integer ?? 900)),
    );
  }

  /// Ждёт, пока человек введёт код. `isCancelled` проверяется перед каждым вопросом.
  Future<Tokens?> waitForApproval(DeviceCode code, {bool Function()? isCancelled}) async {
    var interval = code.interval;
    while (DateTime.now().isBefore(code.expires)) {
      if (_back.isCompleted) _back = Completer();
      await Future.any([pause(interval), _back.future]);
      if (isCancelled?.call() ?? false) return null;
      final int status;
      final Json answer;
      try {
        (status, answer) = await _token({
          'code': code.device,
          'grant_type': 'http://oauth.net/grant_type/device/1.0',
        }).timeout(_patience);
      } on Exception catch (error) {
        // Код вводят в браузере, а свёрнутому приложению Android отключает сеть. Вернутся — спросим снова.
        if (isOffline(error)) continue;
        rethrow;
      }
      switch (answer['error'].string) {
        case 'authorization_pending':
          continue;
        case 'slow_down':
          interval += const Duration(seconds: 5);
        case 'access_denied':
          throw const SignInRequired('Вход отклонён');
        case 'expired_token':
          throw const CodeExpired();
        case _:
          // Сбой сервера не повод просить новый код.
          if (status >= 500) continue;
          return _read(status, answer);
      }
    }
    throw const CodeExpired();
  }

  Future<Tokens> renew(String refresh) async {
    final (status, answer) = await _token({'refresh_token': refresh, 'grant_type': 'refresh_token'});
    if (answer['error'].string == 'invalid_grant') throw const SignInRequired('Вход отозван, войдите снова');
    final fresh = _read(status, answer);
    return (access: fresh.access, refresh: fresh.refresh ?? refresh, expires: fresh.expires);
  }

  static TvKeys? keysIn(String script) {
    final found = RegExp(r'clientId:"([-\w]+\.apps\.googleusercontent\.com)",\s*[$\w]+:"(\w+)"').firstMatch(script);
    return found == null ? null : (id: found.group(1)!, secret: found.group(2)!);
  }

  static Tokens _read(int status, Json answer) {
    if (status ~/ 100 != 2) throw HttpFailure(status);
    final access = answer['access_token'].string;
    if (access == null) throw const BadAnswer();
    // Минута запаса на дорогу запроса.
    final lifetime = Duration(seconds: (answer['expires_in'].integer ?? 3600) - 60);
    return (access: access, refresh: answer['refresh_token'].string, expires: DateTime.now().add(lifetime));
  }

  Future<(int, Json)> _token(Map<String, String> fields) async {
    final keys = await _tvKeys();
    return _post('token', {...fields, 'client_id': keys.id, 'client_secret': keys.secret});
  }

  Future<(int, Json)> _post(String path, Map<String, String> fields) async {
    final answer = await _http.post(Uri.parse('https://oauth2.googleapis.com/$path'), body: fields).timeout(_patience);
    try {
      return (answer.statusCode, Json(jsonDecode(answer.body)));
    } on FormatException {
      return (answer.statusCode, const Json(null));
    }
  }

  /// Свежая пара со страницы, а если она не открылась или изменилась — известная.
  Future<TvKeys> _tvKeys() async {
    if (_keys case final fresh?) return fresh;
    try {
      final page = await _http.get(_tv, headers: {'User-Agent': _television}).timeout(_patience);
      final address = RegExp('id="base-js" src="([^"]+)"').firstMatch(page.body)?.group(1);
      if (address != null) _keys = keysIn((await _http.get(_tv.resolve(address)).timeout(_patience)).body);
    } on Exception {
      // без страницы хватит известной пары
    }
    return _keys ?? _known;
  }
}
