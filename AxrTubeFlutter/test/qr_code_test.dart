import 'package:axrtube/look/qr_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('у кода три угловых квадрата, слишком длинный текст не помещается', () {
    final cells = QrCode.cells('https://www.google.com/device?user_code=ABC-DEF-GHI')!;
    expect((cells.length, cells.first.length), (QrCode.size, QrCode.size));
    for (final (x, y) in const [(0, 0), (QrCode.size - 7, 0), (0, QrCode.size - 7)]) {
      expect([for (var i = 0; i < 7; i++) cells[y + 3][x + i]], [true, false, true, true, true, false, true]);
    }
    expect(QrCode.cells('x' * 107), isNull);
  });
}
