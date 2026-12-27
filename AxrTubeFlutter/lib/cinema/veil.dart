import 'dart:convert';
import 'dart:math';

/// Прячет пароль сети и ключ файла: по Bluetooth сообщения идут подписанными, но открытыми.
/// Гамма выводится из ключа аккаунта и разовой соли, поэтому прочесть их может только свой телефон.
class Veil {
  const Veil(this._key, this._hash);

  final String _key;
  final Future<String> Function(String text) _hash;

  Future<Map<String, Object?>> hide(Map<String, Object?> what) async {
    final chance = Random.secure(), salt = [for (var index = 0; index < 4; index++) chance.nextInt(1 << 32)].join('-');
    return {'salt': salt, 'text': base64Encode(await _mix(utf8.encode(jsonEncode(what)), salt))};
  }

  /// `null`, если это не наше.
  Future<Map<String, Object?>?> open(Object? hidden) async {
    if (hidden case {'salt': final String salt, 'text': final String text}) {
      try {
        final what = jsonDecode(utf8.decode(await _mix(base64Decode(text), salt)));
        return what is Map<String, Object?> ? what : null;
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  Future<List<int>> _mix(List<int> bytes, String salt) async {
    final mixed = <int>[];
    for (var block = 0; mixed.length < bytes.length; block++) {
      final code = await _hash('$_key\nфильм\n$salt\n$block\n$_key');
      for (var at = 0; at + 1 < code.length && mixed.length < bytes.length; at += 2) {
        mixed.add(bytes[mixed.length] ^ int.parse(code.substring(at, at + 2), radix: 16));
      }
    }
    return mixed;
  }
}
