import 'dart:async';

import 'package:flutter/foundation.dart';

import '../account/account.dart';
import '../core/decisions.dart';
import '../core/saved_map.dart';
import '../journal/journal.dart';
import 'channel.dart';
import 'channels.dart';

/// Оценки роликов. Одни на всё приложение: плеер, Shorts и боевой режим всегда показывают одно и то же.
class Opinions extends ChangeNotifier {
  Opinions(this._channels, this._account, this._memory) {
    _account.addListener(_accountChanged);
  }

  static const _log = AppLog('Opinion'), _limit = 600;

  /// Не вышло узнать оценку: чаще этого не переспрашиваем.
  static const _pause = Duration(seconds: 20);

  final Channels _channels;
  final Account _account;
  final SavedMap _memory;
  late final _decisions = Decisions<Rating>((id, wanted) async {
    try {
      await _channels.rate(id, wanted);
    } on Exception catch (error) {
      _log.notice('Оценка «${wanted.name}» не дошла: $error');
      rethrow;
    }
  });
  final _asked = <String>{};
  final _failed = <String, DateTime>{};

  /// `null` — ещё неизвестно.
  Rating? of(String id) => Rating.values.asNameMap()[_memory[id]];

  void _keep(String id, Rating? rating) {
    if (of(id) == rating) return;
    final extra = _memory.keys.length - _limit;
    _memory.addAll({for (final old in _memory.keys.take(extra < 0 ? 0 : extra + 1)) old: null, id: rating?.name});
    notifyListeners();
  }

  /// Сверяется с YouTube: оценку могли поменять на другом устройстве. За один запуск о ролике спрашивает один раз.
  Future<void> ask(String id) async {
    final now = DateTime.now(), failed = _failed[id];
    if (!_account.isSignedIn || failed != null && now.difference(failed) < _pause || !_asked.add(id)) return;
    try {
      final found = await _channels.rating(id);
      if (found == null || !_account.isSignedIn) return;
      // Ответ устарел, пока шёл: спросим снова, когда ролик откроют ещё раз.
      if (_decisions.trusts(id, now)) {
        _keep(id, found);
      } else {
        _asked.remove(id);
      }
    } on Exception catch (error) {
      // Без этой кнопки ролик всё равно играет.
      _asked.remove(id);
      _failed[id] = now;
      _log.notice('Оценка неизвестна: $error');
    }
  }

  /// Нажатие значит то, что человек видит: горящая кнопка гаснет, погасшая загорается.
  /// Неизвестная оценка выглядит погасшей, поэтому такое нажатие её только ставит.
  Future<bool?> press(String id, Rating pressed) {
    final before = of(id), wanted = before == pressed ? Rating.none : pressed;
    _keep(id, wanted);
    return _decisions.make(
      id,
      wanted,
      before: before,
      onRefused: (left) {
        // Обрыв бывает и после того, как YouTube всё принял: при случае сверимся.
        _asked.remove(id);
        _keep(id, left);
      },
    );
  }

  void _accountChanged() {
    if (_account.isSignedIn) return;
    _decisions.forget();
    _asked.clear();
    _memory.addAll({for (final id in _memory.keys) id: null});
    notifyListeners();
  }

  @override
  void dispose() {
    _account.removeListener(_accountChanged);
    super.dispose();
  }
}
