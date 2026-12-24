import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../account/account.dart';
import '../channel/channels.dart';
import '../downloads/fresh_sounds.dart';
import '../account/device_sign_in.dart';
import '../core/device.dart';
import '../core/saved_map.dart';
import '../downloads/sound_library.dart';
import '../feed/feeds.dart';
import '../player/playback.dart';
import '../player/player.dart';
import '../player/sponsors.dart';
import '../transcript/transcripts.dart';
import '../youtube/innertube.dart';
import '../youtube/source_resolver.dart';

/// Всё, из чего собрано приложение. Экраны берут отсюда готовые части.
class Services {
  Services({required this.device, required Player player, required http.Client client, required Directory folder})
    : memory = SavedMap(File('${folder.path}/settings.json')),
      account = Account(DeviceSignIn(client), device) {
    final tube = InnerTube(client, token: account.token);
    final resolver = SourceResolver(tube, client);
    feeds = Feeds(tube);
    channels = Channels(tube);
    library = SoundLibrary(
      Directory('${folder.path}/sounds'),
      device,
      client,
      // Для офлайна берём самый лёгкий звук: он быстрее качается и меньше занимает.
      (id) => resolver.resolve(id, audioOnly: true, lightest: true, fileOnly: true),
    );
    playback = Playback(
      player: player,
      resolve: resolver.resolve,
      saved: (id) => library[id],
      sponsorsOf: Sponsors(client, device.sha256).of,
      memory: memory,
    );
    transcripts = Transcripts(tube, saved: (id) => library[id]);
    fresh = FreshSounds(
      feed: feeds.subscriptions,
      library: library,
      playback: playback,
      device: device,
      memory: memory,
      isSignedIn: () => account.isSignedIn,
    );
  }

  static Future<Services> start() async {
    final device = SystemDevice();
    final services = Services(
      device: device,
      player: SystemPlayer(),
      client: http.Client(),
      folder: Directory(await device.folder()),
    );
    await services.account.restore();
    services.library.resume();
    services.fresh.watch();
    return services;
  }

  final Device device;
  final SavedMap memory;
  final Account account;
  late final Feeds feeds;
  late final Channels channels;
  late final SoundLibrary library;
  late final FreshSounds fresh;
  late final Playback playback;
  late final Transcripts transcripts;

  /// Раскрыт ли плеер на весь экран.
  bool isPlayerOpen = false;

  /// Страницы над вкладками. Свёрнутый плеер и вкладки остаются под ними на месте.
  final pages = GlobalKey<NavigatorState>();
}

/// Раздаёт [Services] экранам.
class Scope extends InheritedWidget {
  const Scope({required this.services, required super.child, super.key});

  final Services services;

  static Services of(BuildContext context) => context.getInheritedWidgetOfExactType<Scope>()!.services;

  @override
  bool updateShouldNotify(Scope old) => old.services != services;
}
