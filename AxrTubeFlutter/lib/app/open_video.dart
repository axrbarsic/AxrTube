import 'dart:async';

import 'package:flutter/material.dart';

import '../channel/channel_screen.dart';
import '../feed/video.dart';
import '../player/player_screen.dart';
import 'services.dart';

/// Включает ролик и раскрывает плеер. Тот, что уже играет, заново не начинается.
void openVideo(BuildContext context, Video video, {List<Video>? from}) {
  final playback = Scope.of(context).playback;
  if (playback.current?.id != video.id || playback.problem != null) unawaited(playback.open(video, from: from));
  openPlayer(context);
}

/// Ссылка из другого приложения может прийти, когда плеер уже раскрыт: второй поверх не нужен.
void openPlayer(BuildContext context) {
  final services = Scope.of(context);
  if (services.isPlayerOpen) return;
  services.isPlayerOpen = true;
  final screen = MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const PlayerScreen());
  unawaited(Navigator.of(context, rootNavigator: true).push(screen).whenComplete(() => services.isPlayerOpen = false));
}

/// Канал открывается под плеером, поэтому плеер сначала сворачивается.
void leavePlayerForChannel(BuildContext context, String id, String title) {
  final pages = Scope.of(context).pages.currentState;
  Navigator.of(context, rootNavigator: true).pop();
  unawaited(
    pages?.push(
      MaterialPageRoute<void>(
        builder: (_) => ChannelScreen(id: id, title: title),
      ),
    ),
  );
}
