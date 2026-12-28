import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../neighbours/beacon.dart';
import '../neighbours/borrower.dart';
import '../neighbours/lender.dart';
import '../neighbours/neighbour.dart';
import '../neighbours/neighbourhood.dart';
import '../neighbours/seal.dart';

/// Ищет в домашней сети свой телевизор и передаёт ему просьбы. Чужой не ответит: у него другой ключ.
class TvFinder extends ChangeNotifier {
  TvFinder(this._beacon, this._client, this._hash, this._keyOf, {this._every = const Duration(seconds: 5)});

  final Beacon _beacon;
  final http.Client _client;
  final Future<String> Function(String text) _hash;
  final String? Function() _keyOf;
  final Duration _every;
  final _heard = <Address>{};
  StreamSubscription<Address>? _calls;
  Timer? _timer;
  bool _isAsking = false, _isAgain = false;

  /// Где телевизор сейчас; `null` — не отзывается.
  Address? address;

  void start() {
    _calls ??= _beacon.shine(0).listen((found) {
      _heard.add(found);
      unawaited(refresh());
    }, onError: (_) {});
    _timer ??= Timer.periodic(_every, (_) => unawaited(refresh()));
  }

  Borrower? get _voice => switch (_keyOf()) {
    final key? => Borrower(_client, Seal(key, _hash), Directory.systemTemp, () async => 0),
    _ => null,
  };

  Future<void> refresh() async {
    // Адрес услышан посреди вопроса: спросим ещё раз, а не через пять секунд.
    if (_isAsking) {
      _isAgain = true;
      return;
    }
    _isAsking = true;
    _isAgain = false;
    try {
      final voice = _voice, known = address;
      Address? found;
      if (voice != null) {
        // Сначала прежний адрес, потом все сразу: у телевизора их несколько, а отвечает не каждый.
        if (known != null && await _isTv(voice, known)) {
          found = known;
        } else {
          final all = [..._heard], answers = await Future.wait([for (final one in all) _isTv(voice, one)]);
          found = [
            for (var index = 0; index < all.length; index++)
              if (answers[index]) all[index],
          ].firstOrNull;
        }
      }
      if (found == address) return;
      address = found;
      notifyListeners();
    } finally {
      _isAsking = false;
      if (_isAgain && address == null) unawaited(refresh());
    }
  }

  /// Порта у нас нет: спрашивать в ответ нечего.
  Future<bool> _isTv(Borrower voice, Address at) async =>
      Greeting.read(await voice.ask(at, '/${Lender.hello}/mac'))?.system == Neighbourhood.tvSystem;

  Future<Object?> tell(Object? order) async {
    final to = address, voice = _voice;
    return to == null || voice == null ? null : voice.tell(to, order);
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_calls?.cancel());
    super.dispose();
  }
}
