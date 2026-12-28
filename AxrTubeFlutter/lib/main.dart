import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/services.dart';
import 'core/device.dart';
import 'home/home_shell.dart';
import 'look/calm_scroll.dart';
import 'look/look.dart';
import 'look/toast.dart';
import 'mac/mac_shell.dart';
import 'player/floating_picture.dart';
import 'sense/sense_binding.dart';
import 'tv/tv_screen.dart';
import 'youtube/player_info.dart';

Future<void> main() async {
  SenseBinding.ensureInitialized();
  final device = SystemDevice(), isDesk = Platform.isMacOS;
  // Плеер системы на Mac тот же, что на iPhone: WebM он не играет.
  if (isDesk) PlayerInfo.skipsWebm = true;
  // Поворачивается только плеер. Телевизор всегда лежит на боку.
  if (!isDesk && !await device.isTelevision()) {
    unawaited(SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]));
  }
  runApp(AxrTubeApp(services: await Services.start(device, isDesk: isDesk)));
}

class AxrTubeApp extends StatelessWidget {
  const AxrTubeApp({required this.services, super.key});

  final Services services;

  @override
  Widget build(BuildContext context) => Scope(
    services: services,
    child: ListenableBuilder(
      listenable: services.settings,
      builder: (context, _) => MaterialApp(
        title: 'AxrTube',
        theme: Look.choose(services.settings, switch (services) {
          Services(isTv: true) => Brightness.dark,
          // На Mac светло, пока человек не выберет другое.
          Services(isDesk: true) => Brightness.light,
          _ => MediaQuery.platformBrightnessOf(context),
        }).theme,
        themeAnimationDuration: Duration.zero,
        debugShowCheckedModeBanner: false,
        builder: (_, child) => FloatingPicture(
          child: ToastLayer(
            toasts: services.toasts,
            child: CalmScroll(calm: services.calm, child: child!),
          ),
        ),
        home: services.isTv
            ? TvScreen(services: services)
            : services.isDesk
            ? const MacShell()
            : const HomeShell(),
      ),
    ),
  );
}
