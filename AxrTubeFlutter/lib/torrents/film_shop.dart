import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../cinema/cinema.dart';
import '../core/device.dart';
import '../feed/video.dart';
import '../feed/wording.dart';
import '../journal/journal.dart';
import '../look/toast.dart';
import '../youtube/errors.dart';
import 'sample.dart';
import 'torrent.dart';
import 'torrents.dart';

/// Открывает фильмы: файл, ссылку magnet или файл .torrent. Смотреть можно сразу, не дожидаясь конца закачки.
class FilmShop extends ChangeNotifier {
  FilmShop(this._device, this._cinema, this.torrents, this._toasts, {required this._show}) {
    _cinema.locate = torrents.locate;
  }

  /// Столько места должно остаться после фильма.
  static const _spare = 2 << 30;

  /// Просмотру потоком хватает и этого.
  static const _little = 300 << 20;

  /// Столько серий становится в очередь за выбранной.
  static const _ahead = 200;

  static const _log = AppLog('Cinema');

  final Device _device;
  final Cinema _cinema;
  final Torrents torrents;
  final Toasts _toasts;

  /// Показать фильм; за ним по порядку идут остальные.
  final Future<void> Function(Video film, List<Video> following) _show;

  /// В раздаче много серий: выбирает человек.
  void Function(Torrent torrent)? onChoose;

  /// Фильм пошёл: пора показать его крупно.
  void Function()? onShown;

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

  /// Содержимое файла .torrent, который отдал сайт.
  Future<void> takeTorrent(List<int> what) => _doing('Открываю…', () => _openTorrent(what));

  Future<void> takeSample() => _doing('Открываю…', () async => _openTorrent(await Sample.read()));

  /// Файл, который уже описала система.
  Future<void> takeFile(Map<Object?, Object?> about) => _doing('Открываю…', () async {
    if (isTorrent('${about['name']}')) return _openTorrent(await torrents.read('${about['uri']}'));
    await _play(about);
  });

  Future<void> play(Torrent torrent, TorrentFile file) => _doing('Открываю…', () => _playFrom(torrent, file));

  /// Скачать заранее, не открывая.
  Future<void> save(Torrent torrent, Iterable<TorrentFile> files) => _quietly(() => _want(torrent, files));

  /// Больше не качать. Докачанные файлы остаются.
  Future<void> hold(Torrent torrent, Iterable<TorrentFile> files) => _quietly(() async {
    final indexes = {for (final file in files) file.index};
    await _choose(torrent, torrent.wanted.difference(indexes));
  });

  /// Раздача, из которой играет этот фильм.
  Torrent? torrentOf(String id) {
    if (!_cinema.isStream(id)) return null;
    final hash = _cinema.addressOf(id)!.path.split('/').first;
    return torrents.all.where((one) => one.id == hash).firstOrNull;
  }

  /// Следующая серия открылась сама: до сих пор её могли не качать.
  Future<void> ready(String id) async {
    if (!_cinema.isStream(id)) return;
    await torrents.wake();
    final index = _cinema.addressOf(id)!.path.split('/').last, torrent = torrentOf(id);
    final file = torrent?.files.where((one) => '${one.index}' == index).firstOrNull;
    if (torrent == null || file == null) throw const Unavailable('Этой раздачи уже нет. Откройте её заново');
    if (!torrent.isWhole(file)) await _supply(torrent, file);
  }

  /// Вернуться к фильму после перезапуска. `false` — он не из раздачи или её уже нет.
  Future<bool> resume(String id) async {
    if (!_cinema.isStream(id)) return false;
    var isFound = true;
    await _doing('Открываю…', () async {
      await torrents.wake();
      final torrent = torrentOf(id), index = _cinema.addressOf(id)!.path.split('/').last;
      final file = torrent?.films.where((one) => '${one.index}' == index).firstOrNull;
      isFound = file != null;
      if (torrent != null && file != null) await _playFrom(torrent, file);
    });
    return isFound;
  }

  /// Дать плееру недостающее: потоком, если движок умеет, иначе вместе с закачкой.
  Future<void> _supply(Torrent torrent, TorrentFile file) async {
    if (!torrents.canStream) return _want(torrent, [file]);
    final free = await _device.freeSpace(), left = file.size * (1 - torrent.partOf(file));
    if (free < _little) throw Unavailable('Телефон заполнен. Освободите хотя бы ${Wording.bytes(_little)}');
    // Велели скачать, а целиком не поместится: тогда просто смотрим.
    if (torrent.isLoading(file) && left + _little > free) {
      await _choose(torrent, torrent.wanted.difference({file.index}));
    }
    _log.notice('[film] показываю потоком, свободно ${free >> 20} МБ');
    await torrents.resume(torrent);
  }

  Future<void> _openTorrent(List<int> what) async {
    work = 'Ищу раздачу…';
    notifyListeners();
    final torrent = await torrents.add(what);
    if (torrent.films.length > 1 && onChoose != null) return onChoose!(torrent);
    await _playFrom(torrent, torrent.films.first);
  }

  Future<void> _playFrom(Torrent torrent, TorrentFile file) async {
    if (!torrent.isWhole(file)) await _supply(torrent, file);
    final films = torrent.films, place = films.indexOf(file);
    final following = [
      for (final next in films.skip(place + 1).take(_ahead)) (await _cinema.keep(_about(torrent, next))).video,
    ];
    await _play(_about(torrent, file), following);
  }

  static Map<Object?, Object?> _about(Torrent torrent, TorrentFile file) => {
    'uri': '${Torrents.addressOf(torrent, file)}',
    'name': file.name,
    'size': file.size,
  };

  /// Под этим номером приложение помнит, где остановились.
  Future<String> idOf(Torrent torrent, TorrentFile file) => _cinema.idOf(_about(torrent, file));

  Future<void> _want(Torrent torrent, Iterable<TorrentFile> files) async {
    final indexes = {for (final file in files) file.index};
    // Начатое докачивается: к нему ещё вернутся.
    final all = {...indexes, ...torrent.wanted};
    final left = torrent.files
        .where((file) => all.contains(file.index))
        .fold(0.0, (sum, file) => sum + file.size * (1 - torrent.partOf(file)));
    if (left + _spare > await _device.freeSpace()) {
      throw Unavailable('Не хватает места: нужно ещё ${Wording.bytes(left.round())}');
    }
    if (!setEquals(all, torrent.wanted)) await _choose(torrent, all);
    await torrents.resume(torrent);
  }

  Future<void> _choose(Torrent torrent, Set<int> files) async {
    await torrents.choose(torrent, files);
    torrent.wanted = files;
    notifyListeners();
  }

  Future<void> _play(Map<Object?, Object?> about, [List<Video> following = const []]) async {
    await _show((await _cinema.keep(about)).video, following);
    onShown?.call();
  }

  Future<void> _quietly(Future<void> Function() job) async {
    try {
      await job();
    } on Exception catch (error) {
      _toasts.show(reasonOf(error), time: const Duration(seconds: 8));
    }
  }

  Future<void> _doing(String what, Future<void> Function() job) async {
    if (work != null) return;
    work = what;
    notifyListeners();
    await _quietly(job);
    work = null;
    notifyListeners();
  }
}
