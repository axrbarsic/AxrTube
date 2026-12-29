import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../app/services.dart';
import '../neighbours/beacon.dart';
import '../torrents/rqbit.dart';
import '../torrents/torrent_road.dart';
import '../tv/film_lend.dart';
import '../tv/tv_finder.dart';
import '../tv/tv_link.dart';
import '../youtube/errors.dart';
import 'mac_link.dart';
import 'rqbit_process.dart';

/// То, что есть только у Mac: поиск телевизора, движок торрентов и раздача фильма телевизору.
extension MacServices on Services {
  void startMac(Directory folder) {
    // Mac только показывает: боевой режим, Shorts и закачки остались телефонам.
    settings
      ..combatMode = false
      ..showShorts = false;
    FilmLend(
      this,
      (_, _) async =>
          finder?.address?.host ?? (throw const Unavailable('Телевизор не отвечает. Откройте на нём AxrTube')),
      onTurn: ({required isOn}) => unawaited(device.keepAlive(isNeeded: isOn)),
    );
    final near = finder = TvFinder(const SystemBeacon(), http.Client(), device.sha256, () => profile.key);
    var wasThere = false;
    near
      ..addListener(() {
        final isThere = near.address != null;
        if (isThere && !wasThere) tv.isOn ? tv.wakeUp() : unawaited(rejoinTv());
        wasThere = isThere;
      })
      ..start();
    profile.addListener(() => unawaited(near.refresh()));
    openShop(
      Rqbit(
        RqbitProcess(
          File('${File(Platform.resolvedExecutable).parent.parent.path}/Resources/rqbit'),
          Directory('${Platform.environment['HOME']}/Movies/AxrTube'),
          Directory('${folder.path}/torrents'),
          memory,
          onStart: (process) => unawaited(const MacLink().closeWithUs(process)),
        ),
        find: () => TorrentRoad.find(needsVpn: settings.torrentsNeedVpn, tunnel: device.tunnel),
      ),
    );
  }
}
