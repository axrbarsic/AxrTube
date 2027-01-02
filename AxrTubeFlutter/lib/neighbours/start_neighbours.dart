import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../app/services.dart';
import 'beacon.dart';
import 'neighbourhood.dart';

extension StartNeighbours on Services {
  void meetNeighbours(Directory folder) {
    final near = neighbours = Neighbourhood(
      library: library,
      beacon: const SystemBeacon(),
      // Свой клиент: обмен внутри дома не идёт в счёт трафика плеера.
      client: http.Client(),
      folder: folder,
      freeSpace: device.freeSpace,
      hash: device.sha256,
      keyOf: () => profile.key,
      isAllowed: () async => settings.sharesDownloads && await device.isUnmetered(),
      isOnScreen: () => WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused,
      system: isTv
          ? Neighbourhood.tvSystem
          : Platform.isIOS
          ? 'iPhone'
          : 'Android',
      onOrder: isTv ? tvHost.obey : null,
    );
    void refresh() => unawaited(near.refresh());
    Listenable.merge([settings, profile]).addListener(refresh);
    refresh();
  }
}
