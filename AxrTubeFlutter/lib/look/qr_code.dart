import 'dart:convert';

import 'package:flutter/material.dart';

/// Квадрат QR-кода: один размер (37 клеток, до 106 байт), для ссылок этого хватает.
abstract final class QrCode {
  static const size = 37;
  static const _data = 108, _check = 26, _align = 30;

  /// Уровень коррекции L, маска 0: пятнадцать служебных битов стандарта.
  static const _format = 0x77C4;

  /// Строки клеток, `true` — тёмная. `null`, если текст не помещается.
  static List<List<bool>>? cells(String text) {
    final bytes = utf8.encode(text);
    if (bytes.length > _data - 2) return null;
    final dark = List.generate(size, (_) => List.filled(size, false));
    final taken = List.generate(size, (_) => List.filled(size, false));
    void put(int x, int y, bool isDark) {
      if (x < 0 || y < 0 || x >= size || y >= size) return;
      dark[y][x] = isDark;
      taken[y][x] = true;
    }

    for (var i = 0; i < size; i++) {
      put(6, i, i.isEven);
      put(i, 6, i.isEven);
    }
    for (final (cx, cy) in const [(3, 3), (size - 4, 3), (3, size - 4)]) {
      _square(cx, cy, 4, (x, y, ring) => put(x, y, ring != 2 && ring != 4));
    }
    _square(_align, _align, 2, (x, y, ring) => put(x, y, ring != 1));
    _putFormat(put);
    _fill(_words(bytes), dark, taken);
    return dark;
  }

  static void _square(int cx, int cy, int reach, void Function(int x, int y, int ring) put) {
    for (var dy = -reach; dy <= reach; dy++) {
      for (var dx = -reach; dx <= reach; dx++) {
        put(cx + dx, cy + dy, dx.abs() > dy.abs() ? dx.abs() : dy.abs());
      }
    }
  }

  static void _putFormat(void Function(int x, int y, bool isDark) put) {
    bool bit(int i) => _format >> i & 1 == 1;
    for (var i = 0; i < 15; i++) {
      i < 6
          ? put(8, i, bit(i))
          : i < 8
          ? put(8, i + 1, bit(i))
          : i == 8
          ? put(7, 8, bit(i))
          : put(14 - i, 8, bit(i));
      i < 8 ? put(size - 1 - i, 8, bit(i)) : put(8, size - 15 + i, bit(i));
    }
    put(8, size - 8, true);
  }

  /// Байты сообщения и коррекция ошибок.
  static List<int> _words(List<int> bytes) {
    final data = [
      0x40 | bytes.length >> 4,
      for (var i = 0; i < bytes.length; i++) (i == 0 ? bytes.length : bytes[i - 1]) << 4 & 0xF0 | bytes[i] >> 4,
      (bytes.isEmpty ? 0 : bytes.last) << 4 & 0xF0,
    ];
    for (var i = 0; data.length < _data; i++) {
      data.add(i.isEven ? 0xEC : 0x11);
    }
    var divisor = [1], root = 1;
    for (var i = 0; i < _check; i++) {
      final longer = [...divisor, 0];
      for (var j = 0; j < divisor.length; j++) {
        longer[j + 1] ^= _times(divisor[j], root);
      }
      divisor = longer;
      root = _times(root, 2);
    }
    final rest = [...data, ...List.filled(_check, 0)];
    for (var i = 0; i < _data; i++) {
      final lead = rest[i];
      for (var j = 0; j < divisor.length; j++) {
        rest[i + j] ^= _times(divisor[j], lead);
      }
    }
    return [...data, ...rest.skip(_data)];
  }

  static int _times(int a, int b) {
    var product = 0;
    for (var i = 7; i >= 0; i--) {
      product = product << 1 ^ (product >> 7) * 0x11D;
      if (b >> i & 1 == 1) product ^= a;
    }
    return product;
  }

  /// Змейка снизу вверх и обратно по две клетки, маска «шахматная доска».
  static void _fill(List<int> words, List<List<bool>> dark, List<List<bool>> taken) {
    var at = 0;
    for (var right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (var step = 0; step < size; step++) {
        final y = (right + 1) & 2 == 0 ? size - 1 - step : step;
        for (final x in [right, right - 1]) {
          if (taken[y][x]) continue;
          final bit = at < words.length * 8 && words[at >> 3] >> (7 - (at & 7)) & 1 == 1;
          dark[y][x] = bit != (x + y).isEven;
          at++;
        }
      }
    }
  }
}

/// QR-код на белой подложке: его читает камера другого устройства.
class QrView extends StatelessWidget {
  const QrView(this.text, {super.key, this.side = 180});

  final String text;
  final double side;

  @override
  Widget build(BuildContext context) {
    final cells = QrCode.cells(text);
    if (cells == null) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: CustomPaint(size: Size.square(side), painter: _QrPainter(cells)),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.cells);

  final List<List<bool>> cells;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / cells.length, ink = Paint()..isAntiAlias = false;
    for (final (y, row) in cells.indexed) {
      for (final (x, isDark) in row.indexed) {
        if (isDark) canvas.drawRect(Rect.fromLTWH(x * step, y * step, step, step), ink);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => !identical(old.cells, cells);
}
