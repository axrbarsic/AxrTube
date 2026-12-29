import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/saved_map.dart';
import 'channels.dart';

/// Картинки каналов. Каждая спрашивается у YouTube один раз и запоминается на диске.
class Avatars extends ChangeNotifier {
  Avatars(this._channels, this._memory);

  static const _atOnce = 4, _limit = 1500;

  final Channels _channels;
  final SavedMap _memory;
  final _asked = <String>{};
  final _waiting = <String>[];
  int _running = 0;

  Uri? operator [](String? id) => switch (_memory[id ?? '']) {
    final String link => Uri.tryParse(link),
    _ => null,
  };

  /// Ставит вопрос в очередь; ответ придёт уведомлением.
  void ask(String? id) {
    if (id == null || id.isEmpty || _memory[id] != null || !_asked.add(id)) return;
    _waiting.add(id);
    unawaited(_run());
  }

  Future<void> _run() async {
    if (_running >= _atOnce || _waiting.isEmpty) return;
    _running++;
    // Последними просят то, что сейчас на экране.
    final id = _waiting.removeLast();
    try {
      final link = await _channels.picture(id);
      if (link != null) {
        final extra = _memory.keys.length - _limit;
        _memory.addAll({for (final old in _memory.keys.take(extra < 0 ? 0 : extra + 1)) old: null, id: '$link'});
        notifyListeners();
      }
    } on Exception {
      _asked.remove(id); // спросим в другой раз
    }
    _running--;
    unawaited(_run());
  }
}
