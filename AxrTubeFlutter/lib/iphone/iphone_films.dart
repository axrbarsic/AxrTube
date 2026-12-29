import 'dart:async';
import 'dart:io';

import '../app/services.dart';
import '../cinema/cinema_file.dart';
import '../cinema/web_film.dart';
import '../neighbours/beacon.dart';
import '../torrents/film_pulse.dart';
import '../torrents/rqbit.dart';
import '../torrents/torrent.dart';
import '../torrents/torrent_road.dart';
import '../torrents/torrents.dart';
import '../tv/film_lend.dart';
import '../tv/tv_link.dart';
import '../tv/tv_ticket.dart';
import '../youtube/errors.dart';
import 'iphone_link.dart';

/// Фильмы и торренты на iPhone.
extension IphoneFilms on Services {
  void startIphoneFilms(Directory folder) {
    const link = IphoneLink();
    openShop(
      Rqbit(
        RqbitInside(Directory('${folder.path}/films'), Directory('${folder.path}/torrents')),
        find: () => TorrentRoad.find(
          needsVpn: settings.torrentsNeedVpn,
          tunnel: device.tunnel,
          mayLoad: () async => settings.torrentsOnCellular || await device.isUnmetered(),
        ),
        isOpen: () => cinema.isStream(playback.current?.id ?? ''),
      ),
    );
    LongWork(films!.torrents, link);

    Address? home() => neighbours?.tvAddress;
    // Файл из раздачи телевизор берёт сам. Отсюда он читает, только если фильм уже весь здесь и дорога домашняя.
    tvTakes = (id) => cinema.isStream(id) && !(_isWhole(id) && home() != null);
    mayLend = (id) => isWebFilm(id) || tvTakes(id) || home() != null || _isWhole(id);
    var isGuest = false;
    FilmLend(
      this,
      (id, ask) async {
        if (home() case final at?) return at.host;
        // Роутер не пускает телефон к телевизору. Тогда напрямую, в сеть самого телевизора. Интернета в ней нет.
        if (!_isWhole(id)) {
          throw const Unavailable('Сначала докачайте фильм: на это время iPhone уходит из домашнего Wi-Fi');
        }
        final net = await cinema.netOf(ask);
        isGuest = true;
        return link.join(net.name, net.secret);
      },
      onTurn: ({required isOn}) {
        unawaited(link.hold('tv', isNeeded: isOn));
        if (isOn || !isGuest) return;
        isGuest = false;
        unawaited(link.leave());
      },
    );
    pulse!
      ..isFarFilm = ((id) => tvTakes(id))
      ..askFar = () async => switch (await tellTv(const {'do': 'pulse'})) {
        {'pulse': final Object told} => FilmPulse.read(told),
        _ => null,
      };
    final lend = tv.lendFilm!;
    tv.lendFilm = (id, ask) => tvTakes(id) ? _ticket(id) : lend(id, ask);
  }

  /// Что посмотреть и у кого взять; следующие серии телевизор включит сам.
  Future<Map<String, Object?>> _ticket(String id) async {
    final hash = cinema.addressOf(id)!.path.split('/').first, files = <String, int>{};
    for (final one in [id, ...tv.upcoming().take(_following).map((video) => video.id)]) {
      final address = cinema.isStream(one) ? cinema.addressOf(one)! : null;
      if (address != null && address.path.startsWith('$hash/')) files[one] = int.parse(address.path.split('/').last);
    }
    return cinema.hide(
      TvTicket(hash, files, await films!.torrents.wayOf(hash), needsVpn: settings.torrentsNeedVpn).toMap(),
    );
  }

  static const _following = 30;

  /// Файл уже целиком на телефоне.
  bool _isWhole(String id) {
    if (!cinema.knows(id)) return false;
    final address = Uri.parse(cinema.fileOf(id).uri);
    if (!address.isScheme(Torrents.scheme)) return true;
    final [hash, index] = address.path.split('/');
    return films!.torrents.all.any(
      (torrent) => torrent.id == hash && torrent.files.any((file) => '${file.index}' == index && torrent.isWhole(file)),
    );
  }
}

/// Пока торрент качается, экран не гаснет, а свёрнутому приложению iOS даёт докачать начатое.
class LongWork {
  LongWork(this._torrents, this._link) {
    _torrents.addListener(_look);
  }

  final Torrents _torrents;
  final IphoneLink _link;
  bool _isOn = false;

  void _look() {
    final busy = [
      for (final torrent in _torrents.all)
        if (torrent.isLive)
          for (final file in torrent.films)
            if (torrent.isLoading(file)) (torrent, file),
    ];
    if (busy.isEmpty) {
      if (!_isOn) return;
      _isOn = false;
      unawaited(_link.hold('load', isNeeded: false));
      return unawaited(_link.rest());
    }
    if (!_isOn) unawaited(_link.hold('load', isNeeded: _isOn = true));
    final (torrent, file) = busy.first;
    unawaited(_link.work(CinemaFile.titleOf(file.name), _detail(busy.length, torrent), _part(busy)));
  }

  static String _detail(int count, Torrent torrent) =>
      count > 1 ? 'Качается, всего в очереди: $count' : 'Качается, раздают: ${torrent.peers}';

  static double _part(List<(Torrent, TorrentFile)> busy) {
    final whole = busy.fold(0, (sum, one) => sum + one.$2.size);
    return whole == 0 ? 0 : busy.fold(0.0, (sum, one) => sum + one.$1.partOf(one.$2) * one.$2.size) / whole;
  }
}
