import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../cinema/cinema.dart';
import '../core/device.dart';
import '../feed/video.dart';
import '../feed/wording.dart';
import '../look/toast.dart';
import '../youtube/errors.dart';
import 'torrent.dart';
import 'torrents.dart';

/// Открывает фильмы: файл, ссылку magnet или файл .torrent. Смотреть можно сразу, не дожидаясь конца закачки.
class FilmShop extends ChangeNotifier {
  FilmShop(this._device, this._cinema, this.torrents, this._toasts, {required this._show}) {
    _cinema.locate = torrents.locate;
  }

  /// Столько места должно остаться после фильма.
  static const _spare = 2 << 30;

  final Device _device;
  final Cinema _cinema;
  final Torrents torrents;
  final Toasts _toasts;
  final Future<void> Function(Video film) _show;

  /// Чем занят; `null` — ничем.
  String? work;

  static bool isTorrent(String text) => text.startsWith('magnet:') || text.toLowerCase().endsWith('.torrent');

  /// Ссылка magnet или путь к файлу: всё, что можно вставить, бросить в окно или открыть из другого приложения.
  Future<void> take(String gift) => _doing('Открываю…', () async {
    final text = gift.trim();
    if (text.startsWith('magnet:')) return _openTorrent(utf8.encode(text));
    final place = text.startsWith('file:') ? Uri.parse(text).toFilePath() : text;
    final name = place.split('/').last;
    if (isTorrent(name)) return _openTorrent(await torrents.read(place));
    if (!Torrent.isFilm(name)) throw const Unavailable('Нужен фильм, файл .torrent или ссылка magnet');
    await _play({'uri': '${Uri.file(place)}', 'name': name, 'size': await _cinema.sizeOf(place)});
  });

  /// Файл, который уже описала система.
  Future<void> takeFile(Map<Object?, Object?> about) => _doing('Открываю…', () async {
    if (isTorrent('${about['name']}')) return _openTorrent(await torrents.read('${about['uri']}'));
    await _play(about);
  });

  Future<void> play(Torrent torrent, TorrentFile file) => _doing('Открываю…', () => _playFrom(torrent, file));

  Future<void> _openTorrent(List<int> what) async {
    work = 'Ищу раздачу…';
    notifyListeners();
    final torrent = await torrents.add(what);
    // Сериал: первая серия, остальные рядом в списке.
    await _playFrom(torrent, torrent.films.first);
  }

  Future<void> _playFrom(Torrent torrent, TorrentFile file) async {
    final left = file.size * (1 - torrent.partOf(file));
    if (left + _spare > await _device.freeSpace()) {
      await torrents.pause(torrent);
      throw Unavailable('Не хватает места: фильму нужно ещё ${Wording.bytes(left.round())}');
    }
    await torrents.choose(torrent, {
      file.index,
      // Начатое докачивается: к нему ещё вернутся.
      for (final one in torrent.films)
        if (torrent.partOf(one) > 0.02) one.index,
    });
    await torrents.resume(torrent);
    await _play({'uri': '${Torrents.addressOf(torrent, file)}', 'name': file.name, 'size': file.size});
  }

  Future<void> _play(Map<Object?, Object?> about) async => _show((await _cinema.keep(about)).video);

  Future<void> _doing(String what, Future<void> Function() job) async {
    if (work != null) return;
    work = what;
    notifyListeners();
    try {
      await job();
    } on Exception catch (error) {
      _toasts.show(reasonOf(error), time: const Duration(seconds: 8));
    } finally {
      work = null;
      notifyListeners();
    }
  }
}
