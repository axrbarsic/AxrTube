import 'dart:io';

import 'package:flutter/foundation.dart';

import 'torrent.dart';

/// Движок торрентов: на Mac это отдельная программа внутри приложения, на телефонах — библиотека.
/// Качается только то, что смотрят, а плеер читает файл с любого места, не дожидаясь конца закачки.
abstract class Torrents extends ChangeNotifier {
  /// Адрес фильма, который ещё качается: `torrent:раздача/номер файла`. Он не меняется от запуска к запуску.
  static const scheme = 'torrent';

  static Uri addressOf(Torrent torrent, TorrentFile file) => Uri(scheme: scheme, path: '${torrent.id}/${file.index}');

  /// Умеет показывать потоком: файл целиком не складывается, просмотренное стирается само.
  bool get canStream => false;

  /// Раздачи, новые сверху.
  List<Torrent> get all;

  Future<void> start();

  /// Движок понадобился прямо сейчас: дождаться, пока он ответит.
  Future<void> wake() async {}

  /// Ссылка magnet или содержимое файла .torrent. Скачиваться сразу начнёт только то, что смотрят.
  Future<Torrent> add(List<int> what);

  /// Качаем только выбранное: остальные серии подождут, пока их не попросят.
  Future<void> choose(Torrent torrent, Set<int> files);
  Future<void> resume(Torrent torrent);
  Future<void> pause(Torrent torrent);
  Future<void> remove(Torrent torrent, {required bool withFiles});

  /// Где плеер возьмёт этот адрес прямо сейчас.
  Uri locate(Uri address) => address;

  /// Файл, который выбрал человек.
  Future<List<int>> read(String place) => File(place).readAsBytes();
}
