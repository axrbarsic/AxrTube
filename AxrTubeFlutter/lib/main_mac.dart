import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'account/account.dart';
import 'account/device_sign_in.dart';
import 'account/profile.dart';
import 'core/device.dart';
import 'core/saved_map.dart';
import 'journal/journal.dart';
import 'look/toast.dart';
import 'mac/film_desk.dart';
import 'mac/mac_home.dart';
import 'mac/mac_link.dart';
import 'mac/quiet_player.dart';
import 'mac/torrents.dart';
import 'mac/tv_finder.dart';
import 'neighbours/beacon.dart';
import 'tv/tv_player.dart';
import 'youtube/innertube.dart';

/// AxrTube для Mac: фильмы с диска и из торрентов сразу на телевизоре.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final device = SystemDevice(), folder = Directory(await device.folder()), client = http.Client();
  Journal.shared = Journal(Directory('${folder.path}/journal'));
  const link = MacLink();
  final memory = SavedMap(File('${folder.path}/settings.json'));
  final account = Account(DeviceSignIn(client), device);
  final profile = Profile(account, InnerTube(client, token: account.token, networkName: device.network), memory);
  final finder = TvFinder(const SystemBeacon(), http.Client(), device.sha256, () => profile.key);
  final movies = Directory('${Platform.environment['HOME']}/Movies/AxrTube');
  final torrents = Torrents(
    File('${File(Platform.resolvedExecutable).parent.parent.path}/Resources/rqbit'),
    movies,
    Directory('${folder.path}/torrents'),
    memory,
    onStart: (process) => unawaited(link.closeWithUs(process)),
  );
  final desk = FilmDesk(
    device: device,
    finder: finder,
    torrents: torrents,
    tv: TvPlayer(const QuietPlayer()),
    memory: memory,
    keyOf: () => profile.key,
    toasts: Toasts(),
  );
  await account.restore();
  unawaited(profile.load());
  unawaited(torrents.start());
  finder.start();
  profile.addListener(() => unawaited(finder.refresh()));
  link.gifts.listen((gift) => unawaited(desk.take(gift)));
  runApp(MacApp(desk: desk, account: account, profile: profile, link: link, openPage: device.openPage));
}
