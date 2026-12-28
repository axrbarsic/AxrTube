import 'package:flutter/services.dart';

/// Пробная раздача, чтобы не искать ссылку: сериал Pioneer One, пять серий. Авторы сами раздают его торрентом
/// по лицензии Creative Commons.
abstract final class Sample {
  static const id = '20ad823c0cc00c18ca08744f121e4daa49633e69', name = 'Pioneer One';
  static const _place = 'assets/pioneer_one.torrent';

  static Future<List<int>> read() async => (await rootBundle.load(_place)).buffer.asUint8List();
}
