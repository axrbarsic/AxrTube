import 'dart:typed_data';

/// Словарь ударений: три миллиона форм слов в 14 МБ. Самих слов в нём нет, только короткие суммы и место ударения.
/// Собирает его `Tools/stress_pack.py`.
class StressBook {
  StressBook(Uint8List bytes) : _data = ByteData.sublistView(bytes);

  static const _shelves = 65536, _head = (_shelves + 1) * 4;
  static const _fork = 0x7F, _yo = 0x80;

  final ByteData _data;

  static int key(String word) {
    var value = 0xCBF29CE484222325;
    for (final letter in word.codeUnits) {
      value = (value ^ letter) * 0x100000001B3;
    }
    value = (value ^ (value >>> 32)) * 0x9E3779B97F4A7C15;
    return value >>> 24;
  }

  /// [place] — ударная буква; `null` — ударение зависит от смысла. [isYo] — на её месте читается «ё».
  /// Слово пишется строчными. Незнакомое слово — `null`.
  ({int? place, bool isYo})? find(String word) {
    final sum = key(word), shelf = sum >>> 24, rest = sum & 0xFFFFFF;
    var low = _data.getUint32(shelf * 4, Endian.little), high = _data.getUint32(shelf * 4 + 4, Endian.little);
    while (low < high) {
      final middle = (low + high) >>> 1, entry = _data.getUint32(_head + middle * 4, Endian.little);
      final here = entry & 0xFFFFFF;
      if (here == rest) {
        final mark = entry >>> 24;
        return mark == _fork ? (place: null, isYo: false) : (place: mark & 0x7F, isYo: mark & _yo != 0);
      }
      if (here < rest) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return null;
  }
}
