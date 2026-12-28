import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../app/services.dart';
import '../neighbours/beacon.dart';
import '../tv/tv_finder.dart';
import '../tv/tv_link.dart';
import 'mac_lend.dart';
import 'mac_link.dart';
import 'rqbit.dart';

/// То, что есть только у Mac: поиск телевизора, движок торрентов и раздача фильма телевизору.
extension MacServices on Services {
  void startMac(Directory folder) {
    // Mac только показывает: боевой режим, Shorts и закачки остались телефонам.
    settings
      ..combatMode = false
      ..showShorts = false;
    MacLend(this);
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
        File('${File(Platform.resolvedExecutable).parent.parent.path}/Resources/rqbit'),
        Directory('${Platform.environment['HOME']}/Movies/AxrTube'),
        Directory('${folder.path}/torrents'),
        memory,
        onStart: (process) => unawaited(const MacLink().closeWithUs(process)),
      ),
    );
  }
}
