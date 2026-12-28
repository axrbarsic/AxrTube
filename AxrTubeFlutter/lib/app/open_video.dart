import 'dart:async';

import 'package:flutter/material.dart';

import '../channel/channel_screen.dart';
import '../feed/video.dart';
import '../mac/mac_player_screen.dart';
import '../player/player_screen.dart';
import 'services.dart';

/// Включает ролик и раскрывает плеер. Тот, что уже играет, заново не начинается.
void openVideo(BuildContext context, Video video) {
  final playback = Scope.of(context).playback;
  if (playback.current?.id != video.id || playback.problem != null || playback.isShort) {
    unawaited(playback.open(video));
  } else if (!playback.state.value.isPlaying && !playback.isOpening) {
    unawaited(playback.player.toggle());
  }
  openPlayer(context);
}

/// Ссылка из другого приложения может прийти, когда плеер уже раскрыт: второй поверх не нужен.
void openPlayer(BuildContext context) {
  final services = Scope.of(context);
  if (services.isPlayerOpen) return;
  services.isPlayerOpen = true;
  final screen = MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => services.isDesk ? const MacPlayerScreen() : const PlayerScreen(),
  );
  unawaited(Navigator.of(context, rootNavigator: true).push(screen).whenComplete(() => services.isPlayerOpen = false));
}

/// Канал открывается в текущей вкладке, поэтому раскрытый плеер сначала сворачивается.
void openChannel(BuildContext context, String id, String title) {
  final services = Scope.of(context);
  if (services.isPlayerOpen) Navigator.of(context, rootNavigator: true).pop();
  services.pages.open(ChannelScreen(id: id, title: title));
}

/// `null`, если YouTube не сказал, чей это ролик.
VoidCallback? channelOpener(BuildContext context, Video video) => switch (video.channelId) {
  final id? when id.isNotEmpty => () => openChannel(context, id, video.channel),
  _ => null,
};
