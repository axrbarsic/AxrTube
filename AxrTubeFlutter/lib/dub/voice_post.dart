import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../journal/journal.dart';
import 'voice_piece.dart';

/// Отправляет готовый голос телевизору. По Bluetooth дорога узкая, и по ней же идут кнопки пульта, поэтому фраза
/// режется на короткие части, а следующая уходит, только когда телевизор принял прежнюю.
class VoicePost {
  VoicePost(this._ask, {required this._place, required this._onLost, this.pause = const Duration(seconds: 2)});

  /// Столько байт уходит за один раз: около половины секунды по Bluetooth.
  static const portion = 4000;
  static const _late = Duration(seconds: 3), _measured = 60000;
  static const _log = AppLog('Dub');

  final Future<Object?> Function(Map<String, Object?> order) _ask;
  final Duration Function() _place;

  /// Телевизор забыл этот ролик: приложение там перезапустили. Нужно начинать сначала.
  final void Function() _onLost;
  final Duration pause;

  final _waiting = <VoicePiece>[];
  String? _id, _run;
  bool _isBusy = false, _hasBegun = false, _isMeasured = false;
  int _sent = 0;
  final _spent = Stopwatch();

  void begin(String id) {
    stop();
    _id = id;
    _run = '${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 20)}';
    _hasBegun = _isMeasured = false;
    _sent = 0;
    _spent.reset();
  }

  void add(String id, VoicePiece piece) {
    if (id != _id) return;
    _waiting
      ..removeWhere((one) => one.index == piece.index)
      ..add(piece);
    unawaited(_send());
  }

  void stop() {
    if (_run != null && _hasBegun) unawaited(_quietly({'do': 'voice'}));
    _id = _run = null;
    _waiting.clear();
  }

  Future<void> _send() async {
    if (_isBusy) return;
    _isBusy = true;
    try {
      while (_waiting.isNotEmpty) {
        final piece = _next();
        _waiting.remove(piece);
        await _deliver(piece);
      }
    } finally {
      _isBusy = false;
    }
  }

  /// Сначала то, что прозвучит раньше. Прошедшее — в последнюю очередь: вдруг перемотают назад.
  VoicePiece _next() {
    final from = _place() - _late;
    return _waiting.reduce((a, b) {
      final isPastA = a.start < from, isPastB = b.start < from;
      if (isPastA != isPastB) return isPastA ? b : a;
      return a.start <= b.start ? a : b;
    });
  }

  Future<void> _deliver(VoicePiece piece) async {
    final run = _run, size = piece.sound.length;
    for (var from = 0; from < size && run == _run;) {
      final to = min(from + portion, size);
      _spent.start();
      final answer = await _quietly({
        'do': 'voice',
        'run': run,
        'id': _id,
        if (!_hasBegun) 'begin': true,
        'index': piece.index,
        'at': piece.start.inMilliseconds,
        'end': piece.end.inMilliseconds,
        'text': piece.text,
        'size': size,
        'from': from,
        'data': base64Encode(piece.sound.sublist(from, to)),
      });
      _spent.stop();
      if (run != _run) return;
      switch (answer) {
        case {'voice': true}:
          _hasBegun = true;
          _sent += to - from;
          from = to;
        case {'voice': false}:
          _log.notice('[dub] $_id: телевизор потерял голос, начинаю сначала');
          _hasBegun = false;
          stop();
          return _onLost();
        case _:
          await Future<void>.delayed(pause);
      }
    }
    if (_isMeasured || _sent < _measured) return;
    _isMeasured = true;
    _log.notice('[dub] $_id: телевизору уходит ${_sent ~/ max(1, _spent.elapsedMilliseconds)} КБ/с');
  }

  Future<Object?> _quietly(Map<String, Object?> order) async {
    try {
      return await _ask(order);
    } on Exception catch (error) {
      _log.notice('[dub] голос не ушёл: $error');
      return null;
    }
  }
}
