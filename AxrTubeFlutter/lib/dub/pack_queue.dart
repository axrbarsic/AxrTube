import 'dart:async';

import 'package:flutter/foundation.dart';

import 'voice_pack.dart';

/// Докачивает наборы файлов по очереди: общая часть у них одна.
abstract class PackQueue extends ChangeNotifier {
  PackQueue(this._pause);

  /// Приложение свернули или моргнул Wi-Fi: докачка продолжается сама.
  static const _attempts = 6;
  final Duration _pause;
  Future<void> _queue = Future.value();

  /// Какая часть скачана; `null` — сейчас не качаем.
  double? part;

  @protected
  Future<bool> bring(VoicePack Function() of) {
    final done = Completer<bool>();
    _queue = _queue.then((_) async {
      final pack = of();
      void tell() {
        part = pack.part;
        notifyListeners();
      }

      pack.addListener(tell);
      for (var attempt = 1; !pack.isReady && attempt <= _attempts; attempt++) {
        if (attempt > 1) await Future<void>.delayed(_pause);
        await pack.fetch();
      }
      pack
        ..removeListener(tell)
        ..dispose();
      part = null;
      notifyListeners();
      done.complete(pack.isReady);
    });
    return done.future;
  }
}
