import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/device.dart';
import '../youtube/errors.dart';
import '../youtube/retry.dart';
import 'device_sign_in.dart';

/// Вход в аккаунт: показывает код, хранит ключ и вовремя его продлевает.
class Account extends ChangeNotifier {
  Account(this._google, this._device);

  static const _secret = 'refresh';

  final DeviceSignIn _google;
  final Device _device;
  String? _refresh;
  Tokens? _tokens;
  Future<Tokens>? _renewal;

  /// Меняется при каждом входе и выходе: опоздавший ответ прошлого входа отбрасывается.
  int _session = 0;

  bool get isSignedIn => _refresh != null;

  /// Код, который надо ввести на сайте Google.
  DeviceCode? code;
  bool isStarting = false;
  String? problem;

  Future<void> restore() async {
    final session = _session;
    final saved = await _device.readSecret(_secret);
    if (session != _session || saved == null) return;
    _refresh = saved;
    notifyListeners();
  }

  /// Действующий ключ. Одновременные просьбы ждут одного продления.
  Future<String?> token() async {
    final refresh = _refresh, now = _tokens;
    if (refresh == null) return null;
    if (now != null && now.expires.isAfter(DateTime.now())) return now.access;
    final session = _session;
    try {
      final fresh = await (_renewal ??= Retry.run(
        'продление входа',
        () => _google.renew(refresh),
        attempts: 2,
      ).whenComplete(() => _renewal = null));
      if (session != _session) return null;
      _tokens = fresh;
      return fresh.access;
    } on SignInRequired {
      if (session == _session) await signOut();
      rethrow;
    }
  }

  Future<void> signIn() async {
    final session = ++_session;
    isStarting = true;
    code = null;
    problem = null;
    notifyListeners();
    try {
      final tokens = await _approved(session);
      if (tokens == null || session != _session) return;
      _tokens = tokens;
      _refresh = tokens.refresh;
      code = null;
      notifyListeners();
      await _device.writeSecret(_secret, tokens.refresh);
    } on Exception catch (error) {
      if (session != _session) return;
      code = null;
      isStarting = false;
      problem = reasonOf(error);
      notifyListeners();
    }
  }

  /// Истёкший код меняется на новый сам, пока открыт экран входа. `null`: вход отменили.
  Future<Tokens?> _approved(int session) async {
    while (true) {
      final fresh = await Retry.run('код входа', _google.requestCode);
      if (session != _session) return null;
      code = fresh;
      isStarting = false;
      notifyListeners();
      try {
        return await _google.waitForApproval(fresh, isCancelled: () => session != _session);
      } on CodeExpired {
        if (session != _session) return null;
      }
    }
  }

  /// Приложение снова на экране: возможно, код уже подтвердили.
  void returned() => _google.hurry();

  /// Закрыт экран с кодом. Прежний вход, если он был, остаётся.
  void cancelSignIn() {
    if (code == null && !isStarting) return;
    _session++;
    code = null;
    isStarting = false;
    notifyListeners();
  }

  Future<void> signOut() async {
    _session++;
    _refresh = null;
    _tokens = null;
    code = null;
    notifyListeners();
    await _device.writeSecret(_secret, null);
  }
}
