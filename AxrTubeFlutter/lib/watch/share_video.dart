import 'dart:async';

import 'package:flutter/widgets.dart';

import '../app/services.dart';
import '../feed/video.dart';
import '../player/playback.dart';

/// Пока человек выбирает, кому отправить, ролик стоит; после возврата играет дальше.
Future<void> shareVideo(Services services, Video video) async {
  final playback = services.playback, wasPlaying = playback.state.value.isPlaying;
  if (wasPlaying) {
    await playback.pause();
    late final AppLifecycleListener listener;
    listener = AppLifecycleListener(
      onResume: () {
        listener.dispose();
        if (playback.current?.id == video.id && !playback.state.value.isPlaying) unawaited(playback.toggle());
      },
    );
  }
  await services.device.share('${video.link}');
}
