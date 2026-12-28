import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../journal/journal.dart';
import '../neighbours/seal.dart';
import 'air.dart';

/// Просьбы телевизору и его ответы по Bluetooth. Подпись та же, что в домашней сети: чужой телефон рядом
/// командовать не сможет, а чужой телевизор за свой не сойдёт.
class TvAir {
  TvAir(
    this._air, {
    required this._hash,
    required this._keyOf,
    required this._isAllowed,
    this._onOrder,
    this.patience = const Duration(seconds: 8),
    this.again = const Duration(seconds: 15),
  });

  static const _log = AppLog('TV');

  final Air _air;
  final Future<String> Function(String text) _hash;
  final String? Function() _keyOf;
  final bool Function() _isAllowed;

  /// Есть только у телевизора.
  final Future<Object?> Function(Object? order)? _onOrder;
  final Duration patience, again;

  /// Рядом телевизор с AxrTube и тем же аккаунтом.
  final hasTv = ValueNotifier(false);

  final _desks = <String, ParcelDesk>{};
  final _waiting = <int, ({String peer, Completer<Object?> answer})>{};
  StreamSubscription<AirNews>? _news;
  Seal? _seal;
  String? _key, _tv;
  int _number = 0;

  bool get _isTv => _onOrder != null;

  /// Сменился аккаунт, приложение ушло с экрана или вернулось.
  void refresh() {
    final key = _isAllowed() ? _keyOf() : null;
    if (key == _key) return;
    close();
    if (_isTv) unawaited(_air.guard(key));
    if (key == null) return;
    _key = key;
    _seal = Seal(key, _hash);
    _news = _air.open(isTv: _isTv).listen(_heard, onError: (Object error) => _log.notice('[air] $error'));
  }

  void close() {
    unawaited(_news?.cancel());
    _news = null;
    _seal = null;
    _key = null;
    for (final peer in {..._desks.keys, for (final one in _waiting.values) one.peer}) {
      _lost(peer);
    }
  }

  /// `null` — телевизора рядом нет или он не отозвался.
  Future<Object?> tell(Object? order) async {
    // Приложение только что вернулось на экран, и связь ещё восстанавливается: нажатие не должно пропасть.
    if (_tv == null && _seal != null && order is Map && order['do'] != 'look') await _arrival();
    final tv = _tv;
    return tv == null ? null : await _ask(tv, order);
  }

  Future<void> _arrival() async {
    final near = Completer<void>();
    void look() {
      if (hasTv.value && !near.isCompleted) near.complete();
    }

    hasTv.addListener(look);
    await near.future.timeout(patience ~/ 2, onTimeout: () {});
    hasTv.removeListener(look);
  }

  void _heard(AirNews news) {
    final peer = news.peer;
    if (news.isNear == false) return _lost(peer);
    if (news.isNear == true) {
      _desks[peer] = ParcelDesk();
      if (!_isTv) unawaited(_meet(peer));
    }
    final desk = _desks[peer], data = news.data;
    if (desk == null || data == null) return;
    try {
      for (final text in desk.take(data)) {
        unawaited(_read(peer, text));
      }
    } on FormatException catch (error) {
      _log.notice('[air] непонятное сообщение: ${error.message}');
      _desks[peer] = ParcelDesk();
    }
  }

  void _lost(String peer) {
    _desks.remove(peer);
    for (final number in [
      for (final MapEntry(:key, :value) in _waiting.entries)
        if (value.peer == peer) key,
    ]) {
      _waiting.remove(number)?.answer.complete(null);
    }
    if (_tv != peer) return;
    _log.notice('[air] телевизор пропал');
    _tv = null;
    hasTv.value = false;
  }

  /// Телевизором своим он считается, только когда ответил с верной подписью.
  Future<void> _meet(String peer) async {
    final desk = _desks[peer];
    var isFirst = true;
    while (desk != null && _desks[peer] == desk) {
      if (await _ask(peer, const {'do': 'look'}) != null) {
        if (_desks[peer] != desk) return;
        _log.notice('[air] рядом телевизор');
        _tv = peer;
        hasTv.value = true;
        return;
      }
      if (isFirst) _log.notice('[air] телевизор рядом есть, но не отвечает: возможно, там другой аккаунт');
      isFirst = false;
      await Future<void>.delayed(again);
    }
  }

  Future<Object?> _ask(String peer, Object? order) async {
    final seal = _seal, number = ++_number, answer = Completer<Object?>();
    if (seal == null) return null;
    _waiting[number] = (peer: peer, answer: answer);
    try {
      await _send(seal, peer, 'ask', number, order);
      return await answer.future.timeout(patience, onTimeout: () => null);
    } on PlatformException catch (error) {
      _log.notice('[air] просьба не ушла: ${error.message}');
      return null;
    } finally {
      _waiting.remove(number);
    }
  }

  Future<void> _send(Seal seal, String peer, String what, int number, Object? body) async {
    final text = jsonEncode(body), signed = await seal.of('$what $number', text);
    final all = {'what': what, 'number': number, 'at': signed[Seal.time], 'sign': signed[Seal.sign], 'body': text};
    await _air.send(peer, Parcel.wrap(jsonEncode(all)));
  }

  Future<void> _read(String peer, String text) async {
    final seal = _seal, onOrder = _onOrder;
    if (seal == null) return;
    try {
      if (jsonDecode(text) case {
        'what': final String what,
        'number': final int number,
        'at': final String at,
        'sign': final String sign,
        'body': final String body,
      } when what == (_isTv ? 'ask' : 'answer')) {
        if (!await seal.isOurs('$what $number', body, at: at, signed: sign)) return;
        final heard = jsonDecode(body);
        if (onOrder != null) {
          await _send(seal, peer, 'answer', number, await onOrder(heard));
        } else if (_waiting[number] case (peer: final asked, :final answer) when asked == peer && !answer.isCompleted) {
          answer.complete(heard);
        }
      }
    } on FormatException {
      // Не наше сообщение.
    } on PlatformException catch (error) {
      _log.notice('[air] ответ не ушёл: ${error.message}');
    }
  }
}
