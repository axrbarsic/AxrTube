import 'package:flutter/material.dart';

import '../look/look.dart';
import '../look/press.dart';
import '../player/playback.dart';
import '../player/player.dart';
import '../torrents/film_episodes.dart';
import '../torrents/film_shop.dart';
import '../torrents/pulse_panel.dart';
import '../torrents/pulse_watch.dart';
import '../tv/axr_mark.dart';

/// Под плеером у фильма с телефона: название и озвучки. Лайков, комментариев и похожих у файла нет.
class CinemaDetails extends StatelessWidget {
  const CinemaDetails({required this.playback, this.pulse, this.films, this.takesItself = false, super.key});

  /// Есть у фильма из раздачи.
  final PulseWatch? pulse;
  final FilmShop? films;

  /// Раздачу телевизор берёт сам, без телефона.
  final bool takesItself;

  final Playback playback;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([playback, playback.state]),
    builder: (context, _) {
      final id = playback.current?.id, torrent = id == null ? null : films?.torrentOf(id);
      final look = Look.of(context), state = playback.state.value, sounds = state.sounds, words = state.words;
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
                ? 'Фильм'
                : takesItself
                ? state.receiver!.says ?? 'Телевизор качает и показывает фильм сам, этот телефон — пульт'
                : 'Телевизор читает фильм отсюда. Экран можно погасить.',
            style: TextStyle(fontSize: 14, color: look.secondary),
          ),
          if (pulse case final pulse? when pulse.isOn || pulse.isFar) PulsePanel(watch: pulse, playback: playback),
          if (sounds.isNotEmpty && !sounds.any((sound) => sound.isSelected)) ...[
            const SizedBox(height: 16),
            Text(
              'Звука не будет: ${sounds.map((sound) => sound.name).join(', ')}',
              style: const TextStyle(fontSize: 15, color: AxrMark.red),
            ),
          ],
          if (sounds.length > 1)
            _Choice(title: 'Озвучка', tracks: sounds, onChoose: (sound) => playback.player.setSound(sound)),
          if (words.isNotEmpty)
            _Choice(
              title: 'Субтитры',
              tracks: [
                (
                  language: '',
                  name: 'Без субтитров',
                  isOriginal: false,
                  isSelected: !words.any((one) => one.isSelected),
                ),
                ...words,
              ],
              onChoose: (track) => playback.player.setWords(track.isEmpty ? null : track),
            ),
          if (torrent != null && torrent.films.length > 1)
            FilmEpisodes(key: ValueKey(torrent.id), torrent: torrent, current: id!),
        ],
      );
    },
  );
}

/// Список дорожек, из которых играет одна.
class _Choice extends StatelessWidget {
  const _Choice({required this.title, required this.tracks, required this.onChoose});

  final String title;
  final List<SoundTrack> tracks;
  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Text(
          title,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: look.primary),
        ),
        for (final track in tracks)
          Press(
            label: track.name,
            onTap: () => onChoose(track.language),
            child: SizedBox(
              height: 48,
              child: Row(
                spacing: 12,
                children: [
                  Icon(
                    track.isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                    size: 22,
                    color: track.isSelected ? AxrMark.red : look.secondary,
                  ),
                  Expanded(
                    child: Text(
                      track.name,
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
    );
  }
}
