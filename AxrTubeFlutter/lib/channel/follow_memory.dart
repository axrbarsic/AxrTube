import '../core/saved_map.dart';

/// Что известно о подписках аккаунта. Переживает перезапуск: верная кнопка видна сразу и без сети.
class FollowMemory {
  FollowMemory(this._memory);

  /// Список подписок собирается из ленты, а она помнит отписанных долго.
  static const _listLag = Duration(hours: 6);

  final SavedMap _memory;

  Map<String, Object?> _map(String key) => switch (_memory[key]) {
    final Map<String, Object?> saved => saved,
    _ => const {},
  };

  /// Лента называет канал именем «@…», а плеер номером «UC…»: это один канал, и подписка у него одна.
  String idOf(String id) => switch (id.startsWith('@') ? _map('names')[id] : null) {
    final String known => known,
    _ => id,
  };

  bool isSame(String a, String b) => a == b || idOf(a) == idOf(b);

  /// Имя и номер принадлежат одному каналу. `true`, если это новость.
  bool meet(String? name, String? id) {
    if (name == null || id == null || !name.startsWith('@') || !id.startsWith('UC') || idOf(name) == id) return false;
    final known = {..._map('known')}, underName = known.remove(name);
    if (underName != null) known.putIfAbsent(id, () => underName);
    _memory.addAll({
      'names': {..._map('names'), name: id},
      'known': known,
    });
    return true;
  }

  /// `null` — неизвестно.
  bool? operator [](String id) => switch (_map('known')[idOf(id)]) {
    final bool isOn => isOn,
    _ => null,
  };

  /// Так решил человек или прямо ответил YouTube: список из ленты с этим не спорит.
  void decide(String id, {required bool? isOn}) {
    final key = idOf(id);
    _memory.addAll({
      'known': <String, Object?>{..._map('known'), key: isOn}..removeWhere((_, value) => value == null),
      'decided': {
        for (final MapEntry(key: other, :value) in _map('decided').entries)
          if (other != key && _isFresh(value)) other: value,
        if (isOn != null) key: DateTime.now().millisecondsSinceEpoch,
      },
    });
  }

  static bool _isFresh(Object? at) =>
      at is int && DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at)) < _listLag;

  /// Решённое недавно; `null` — верить списку.
  bool? decided(String id) => _isFresh(_map('decided')[idOf(id)]) ? this[id] : null;

  /// Каналы из списка подписок.
  void learn(Iterable<String> ids) {
    final fresh = [
      for (final id in ids)
        if (this[id] != true) idOf(id),
    ];
    if (fresh.isNotEmpty) _memory['known'] = {..._map('known'), for (final id in fresh) id: true};
  }

  void forget() => _memory.addAll({'known': null, 'decided': null});
}
