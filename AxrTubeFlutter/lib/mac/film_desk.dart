import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../cinema/cinema_file.dart';
import '../cinema/veil.dart';
import '../core/device.dart';
import '../core/saved_map.dart';
import '../feed/video.dart';
import '../feed/wording.dart';
import '../look/toast.dart';
import '../player/player.dart';
import '../tv/tv_player.dart';
import '../youtube/errors.dart';
import 'film_bytes.dart';
import 'film_lines.dart';
import 'torrent.dart';
import 'torrents.dart';
import 'tv_finder.dart';

/// Стол с фильмами: что показать на телевизоре и как им управлять.
class FilmDesk extends ChangeNotifier {
  FilmDesk({
    required this._device,
    required this.finder,
    required this.torrents,
    required this.tv,
    required this._memory,
    required this._keyOf,
    required this.toasts,
  }) {
    tv
      ..hand = (_memory['hand'] ??= DateTime.now().microsecondsSinceEpoch.toRadixString(36)) as String
      ..current = (() => film)
      ..lendFilm = _lend
      ..onTaken = _taken
      ..onTurn = ((video, _) => _turned(video));
    _hearing = tv.states.listen(_heard);
    finder.addListener(_found);
  }

  /// Столько места должно остаться после фильма.
  static const _spare = 2 << 30;

  final Device _device;
  final TvFinder finder;
  final Torrents torrents;
  final TvPlayer tv;
  final Toasts toasts;
  final SavedMap _memory;
  final String? Function() _keyOf;
  late final StreamSubscription<PlayerState> _hearing;

  /// Что идёт на телевизоре.
  Video? film;
  PlayerState state = const PlayerState();

  /// Чем занят стол; `null` — ничем.
  String? work;
  FilmBytes? _bytes;
  FilmLines? _lines;

  /// Путь к файлу, ссылка magnet или файл .torrent: всё, что можно бросить в окно.
  Future<void> take(String gift) => _doing('Открываю…', () async {
    final text = gift.trim();
    if (text.startsWith('magnet:')) return _openTorrent(utf8.encode(text));
    final file = File(text.startsWith('file:') ? Uri.parse(text).toFilePath() : text);
    if (!file.existsSync()) throw const Unavailable('Нужен файл с фильмом, файл .torrent или ссылка magnet');
    final name = file.uri.pathSegments.last;
    if (name.toLowerCase().endsWith('.torrent')) return _openTorrent(await file.readAsBytes());
    if (!Torrent.isFilm(name)) throw Unavailable('«$name» не похож на фильм');
    await _show(await _about(name, await file.length()), DiskFilm(file));
  });

  Future<void> _openTorrent(List<int> what) async {
    work = 'Ищу раздачу…';
    notifyListeners();
    final torrent = await torrents.add(what);
    // Сериал: первая серия, остальные рядом в списке.
    await _playFrom(torrent, torrent.films.first);
  }

  Future<void> play(Torrent torrent, TorrentFile file) => _doing('Открываю…', () => _playFrom(torrent, file));

  Future<void> _playFrom(Torrent torrent, TorrentFile file) async {
    final left = file.size * (1 - torrent.partOf(file));
    if (left + _spare > await _device.freeSpace()) {
      await torrents.pause(torrent);
      throw Unavailable('Не хватает места: фильму нужно ещё ${Wording.bytes(left.round())}');
    }
    final wanted = {
      file.index,
      // Начатое докачивается: к нему ещё вернутся.
      for (final one in torrent.films)
        if (torrent.partOf(one) > 0.02) one.index,
    };
    await torrents.choose(torrent, wanted);
    await torrents.resume(torrent);
    await _show(await _about(file.name, file.size), torrents.bytes(torrent, file));
  }

  Future<Video> _about(String name, int size) async =>
      (await CinemaFile.of({'uri': '', 'name': name, 'size': size}, _device.sha256)).video;

  Future<void> _show(Video next, FilmBytes bytes) async {
    if (_keyOf() == null) throw const Unavailable('Сначала войдите в тот же аккаунт, что и на телевизоре');
    if (finder.address == null) await finder.refresh();
    if (finder.address == null) throw const Unavailable('Телевизор не отвечает. Откройте на нём AxrTube');
    film = next;
    _bytes = bytes;
    state = const PlayerState(isLoading: true);
    notifyListeners();
    if (!tv.isOn) await tv.connect(finder.tell, showsOwn: true);
    await tv.open(tv.sourceOf(next.id), start: _placeOf(next.id));
    unawaited(_device.keepAlive(isNeeded: true));
  }

  Duration _placeOf(String id) => Duration(milliseconds: _memory['place $id'] as int? ?? 0);

  Future<Map<String, Object?>> _lend(String id, TellTv ask) async {
    final key = _keyOf(), at = finder.address, bytes = _bytes;
    if (key == null || at == null || bytes == null) throw const Unavailable('Телевизор не отвечает');
    final veil = Veil(key, _device.sha256), answer = await ask({'do': 'door', 'claims': true});
    final door = await veil.open(answer is Map ? answer['door'] : null);
    if (door case {'port': final int port, 'key': final String secret}) {
      _lines?.close();
      _lines = FilmLines(at.host, port, secret, bytes)..start();
      return veil.hide({'door': secret});
    }
    throw const Unavailable('Обновите AxrTube на телевизоре');
  }

  Future<void> _doing(String what, Future<void> Function() job) async {
    if (work != null) return;
    work = what;
    notifyListeners();
    try {
      await job();
    } on Exception catch (error) {
      toasts.show(reasonOf(error), time: const Duration(seconds: 8));
    } finally {
      work = null;
      notifyListeners();
    }
  }

  void _heard(PlayerState now) {
    state = now;
    final id = film?.id, length = now.duration ?? Duration.zero;
    if (id != null && now.videoId == id && now.isPlaying && now.position > const Duration(seconds: 30)) {
      final isOver = now.isEnded || length > Duration.zero && length - now.position < const Duration(minutes: 3);
      final place = isOver ? null : now.position.inSeconds * 1000, before = _memory['place $id'] as int? ?? 0;
      if (place == null || (place - before).abs() > 10000) _memory['place $id'] = place;
    }
    notifyListeners();
  }

  void _found() {
    if (finder.address != null && tv.isOn) tv.wakeUp();
    notifyListeners();
  }

  /// Пульт забрал телефон: фильм читается отсюда по-прежнему.
  void _taken() {
    toasts.show('Теперь телевизором управляет телефон');
    film = null;
    notifyListeners();
  }

  /// На телевизоре включили другое.
  void _turned(Video video) {
    // Наш фильм ещё в пути, а телевизор рассказывает о прежнем.
    if (work != null) return;
    film = video;
    if (!isCinema(video.id)) _rest();
    notifyListeners();
  }

  Future<void> stop() async {
    film = null;
    await tv.disconnect();
    _rest();
    notifyListeners();
  }

  void _rest() {
    _lines?.close();
    _lines = null;
    unawaited(_device.keepAlive(isNeeded: false));
  }

  Future<void> skip(Duration step) {
    final to = state.position + step, end = state.duration;
    return tv.seek(to.isNegative ? Duration.zero : (end != null && to > end ? end : to));
  }

  @override
  void dispose() {
    unawaited(_hearing.cancel());
    finder.removeListener(_found);
    _rest();
    super.dispose();
  }
}
