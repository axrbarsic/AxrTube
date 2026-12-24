import 'package:flutter/material.dart';

import '../app/look.dart';
import '../app/services.dart';
import 'playback.dart';
import 'seek_bar.dart';

/// Кнопки плеера в одну строку без прокрутки.
class PlayerControls extends StatelessWidget {
  const PlayerControls({required this.playback, super.key});

  static const _speeds = [1.0, 1.25, 1.5, 1.75, 2.0, 0.75];
  static const _step = Duration(seconds: 10);

  final Playback playback;

  @override
  Widget build(BuildContext context) {
    final library = Scope.of(context).library, video = playback.current;
    if (video == null) return const SizedBox.shrink();
    return Column(
      children: [
        SeekBar(playback: playback),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              iconSize: 32,
              tooltip: 'Прошлый',
              onPressed: playback.previous,
              icon: const Icon(Icons.skip_previous),
            ),
            IconButton(
              iconSize: 34,
              tooltip: 'Назад на 10 секунд',
              onPressed: () => playback.skip(-_step),
              icon: const Icon(Icons.replay_10),
            ),
            _PlayButton(playback: playback),
            IconButton(
              iconSize: 34,
              tooltip: 'Вперёд на 10 секунд',
              onPressed: () => playback.skip(_step),
              icon: const Icon(Icons.forward_10),
            ),
            IconButton(
              iconSize: 32,
              tooltip: 'Следующий',
              onPressed: playback.hasNext ? playback.next : null,
              icon: const Icon(Icons.skip_next),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _Toggle(
              icon: Icons.videocam_outlined,
              name: 'Видео',
              isOn: playback.withPicture,
              onPressed: () => playback.setPicture(isOn: !playback.withPicture),
            ),
            _Toggle(
              icon: Icons.network_check,
              name: 'Лёгкий',
              isOn: playback.isLight,
              onPressed: () => playback.setLight(isOn: !playback.isLight),
            ),
            _Toggle(
              icon: Icons.speed,
              name: '${'${playback.speed}'.replaceFirst('.0', '').replaceFirst('.', ',')}×',
              isOn: playback.speed != 1,
              onPressed: () => playback.setSpeed(_speeds[(_speeds.indexOf(playback.speed) + 1) % _speeds.length]),
            ),
            ListenableBuilder(
              listenable: library,
              builder: (context, _) {
                final progress = library.progress(video.id);
                return _Toggle(
                  icon: progress == 1 ? Icons.download_done : Icons.download,
                  name: progress == null || progress == 1 ? 'Скачать' : '${(progress * 100).round()} %',
                  isOn: progress != null,
                  onPressed: progress == null ? () => library.download(video) : null,
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.playback});

  final Playback playback;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: playback.state,
    builder: (context, state, _) => IconButton.filled(
      iconSize: 44,
      tooltip: state.isPlaying ? 'Пауза' : 'Играть',
      onPressed: playback.isOpening ? null : playback.player.toggle,
      icon: playback.isOpening || state.isLoading
          ? const SizedBox.square(
              dimension: 44,
              child: Padding(padding: EdgeInsets.all(6), child: CircularProgressIndicator()),
            )
          : Icon(state.isPlaying ? Icons.pause : Icons.play_arrow),
    ),
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.icon, required this.name, required this.isOn, required this.onPressed});

  final IconData icon;
  final String name;
  final bool isOn;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onPressed,
    child: SizedBox(
      width: 76,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            Icon(icon, color: isOn ? Look.mint : null),
            Text(name, maxLines: 1, style: TextStyle(fontSize: 12, color: isOn ? Look.mint : Look.quiet)),
          ],
        ),
      ),
    ),
  );
}
