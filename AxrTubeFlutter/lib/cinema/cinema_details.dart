import 'package:flutter/material.dart';

import '../look/look.dart';
import '../look/press.dart';
import '../player/playback.dart';
import '../tv/axr_mark.dart';

/// Под плеером у фильма с телефона: название и озвучки. Лайков, комментариев и похожих у файла нет.
class CinemaDetails extends StatelessWidget {
  const CinemaDetails({required this.playback, super.key});

  final Playback playback;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([playback, playback.state]),
    builder: (context, _) {
      final look = Look.of(context), state = playback.state.value, sounds = state.sounds;
      return ListView(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
        children: [
          Text(
            playback.current?.title ?? '',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: look.primary),
          ),
          const SizedBox(height: 6),
          Text(
            state.receiver == null
                ? 'Фильм с телефона'
                : 'Телевизор читает фильм с этого телефона. Экран можно погасить.',
            style: TextStyle(fontSize: 14, color: look.secondary),
          ),
          if (sounds.isNotEmpty && !sounds.any((sound) => sound.isSelected)) ...[
            const SizedBox(height: 16),
            Text(
              'Звука не будет: ${sounds.map((sound) => sound.name).join(', ')}',
              style: const TextStyle(fontSize: 15, color: AxrMark.red),
            ),
          ],
          if (sounds.length > 1) ...[
            const SizedBox(height: 20),
            Text(
              'Озвучка',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: look.primary),
            ),
            for (final sound in sounds)
              Press(
                label: sound.name,
                onTap: () => playback.player.setSound(sound.language),
                child: SizedBox(
                  height: 48,
                  child: Row(
                    spacing: 12,
                    children: [
                      Icon(
                        sound.isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                        size: 22,
                        color: sound.isSelected ? AxrMark.red : look.secondary,
                      ),
                      Expanded(
                        child: Text(
                          sound.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15, color: look.primary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      );
    },
  );
}
