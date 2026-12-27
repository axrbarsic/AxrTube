/// Подпись сообщений между своими телефонами. Ключ выводится из аккаунта, который открыт на обоих, и по сети
/// не идёт; вход в аккаунт в нём не участвует.
class Seal {
  Seal(this._key, this._hash, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const time = 'x-axr-time', sign = 'x-axr-sign';

  /// Дольше подпись не живёт: подслушанное старое сообщение не повторить.
  static const _life = Duration(minutes: 5);

  final String _key;
  final Future<String> Function(String text) _hash;
  final DateTime Function() _now;

  Future<Map<String, String>> of(String what, String body) async {
    final at = '${_now().millisecondsSinceEpoch}';
    return {time: at, sign: await _sign(what, at, body)};
  }

  Future<bool> isOurs(String what, String body, {required String? at, required String? signed}) async {
    final sent = int.tryParse(at ?? '');
    if (sent == null || signed == null) return false;
    if (_now().difference(DateTime.fromMillisecondsSinceEpoch(sent)).abs() > _life) return false;
    return signed == await _sign(what, at!, body);
  }

  /// Ключ с обеих сторон: приписать что-нибудь к чужой подписи не выйдет.
  Future<String> _sign(String what, String at, String body) async =>
      _hash('$_key\n${await _hash('$_key\n$what\n$at\n$body')}\n$_key');
}
