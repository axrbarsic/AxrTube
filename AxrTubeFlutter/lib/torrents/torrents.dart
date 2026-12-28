import 'dart:io';

import 'package:flutter/foundation.dart';

import '../youtube/errors.dart';
import 'film_pulse.dart';
import 'torrent.dart';

/// Где искать раздачу: трекеры и адреса тех, кто уже раздаёт.
typedef TorrentWay = ({List<String> trackers, List<String> peers});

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

  /// Что прямо сейчас происходит с этим файлом; `null` — сказать нечего.
  Future<FilmPulse?> pulse(String torrent, int file) async {
    final one = all.where((one) => one.id == torrent).firstOrNull;
    final about = one?.files.where((one) => one.index == file).firstOrNull;
    if (one == null || about == null) return null;
    return FilmPulse(peers: one.peers, speed: one.speed, part: one.partOf(about), size: about.size);
  }

  /// Что нужно другому устройству, чтобы сразу открыть ту же раздачу.
  Future<TorrentWay> wayOf(String torrent) async => (trackers: const <String>[], peers: const <String>[]);

  /// Стереть всё, что только смотрели. Скачанное по просьбе остаётся.
  Future<void> sweep() async {}

  /// Где плеер возьмёт этот адрес прямо сейчас.
  Uri locate(Uri address) => address;

  /// Файл, который выбрал человек.
  Future<List<int>> read(String place) async {
    try {
      return await File(place).readAsBytes();
    } on FileSystemException {
      // Система отдаёт файл на время: пока выбирали, он мог пропасть.
      throw const Unavailable('Файл торрента уже недоступен. Выберите его ещё раз');
    }
  }
}
