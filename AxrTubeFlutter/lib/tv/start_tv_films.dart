import 'dart:io';

import '../app/services.dart';
import '../torrents/pulse_watch.dart';
import '../torrents/pulse_words.dart';
import '../torrents/rqbit.dart';
import '../torrents/torrent_road.dart';
import 'rqbit_tv.dart';
import 'tv_films.dart';

/// Фильмы из раздач на телевизоре.
extension StartTvFilms on Services {
  void startTvFilms(Directory folder) {
    final torrents = Rqbit(
      RqbitTv(device.programs, folder),
      find: () => TorrentRoad.find(needsVpn: cinema.needsVpn, tunnel: device.tunnel),
    );
    tvFilms = TvFilms(torrents, cinema);
    final watch = pulse = PulseWatch(torrents, playback, cinema);
    // Пока фильм ждёт, телефон показывает то же, что и телевизор.
    tvHost.says = () => watch.isOn && watch.isWaiting && playback.problem == null
        ? PulseWords.now(watch.pulse, isWaiting: true, speed: watch.speed, supply: watch.supply, problem: watch.problem)
        : null;
    tvHost.pulse = () async {
      // Пока фильм идёт без задержек, на телевизоре за пульсом никто не следит.
      if (!watch.isOn) return null;
      await watch.beat();
      return watch.pulse?.toMap(speed: watch.speed);
    };
  }
}
