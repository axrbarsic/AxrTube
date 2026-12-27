import 'dart:async';

import 'package:flutter/material.dart';

import '../feed/wording.dart';
import '../player/receiver.dart';
import '../tv/axr_mark.dart';
import 'film_desk.dart';

/// Пульт внизу окна. Те же паузу и перемотку делает пульт самого телевизора.
class MacRemote extends StatefulWidget {
  const MacRemote({required this.desk, super.key});

  final FilmDesk desk;

  @override
  State<MacRemote> createState() => _MacRemoteState();
}

class _MacRemoteState extends State<MacRemote> {
  static const _step = Duration(seconds: 10);

  /// Куда тянут полосу; до отпускания телевизор не трогаем.
  double? _pulled;

  @override
  Widget build(BuildContext context) {
    final desk = widget.desk, state = desk.state, length = state.duration ?? Duration.zero;
    final most = length.inMilliseconds.toDouble(), now = state.position.inMilliseconds.toDouble();
    final place = _pulled ?? now, sounds = state.sounds, isLost = state.receiver?.stage == ReceiverStage.failed;
    return Container(
      color: Colors.black54,
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
      child: Column(
        children: [
          Row(
            spacing: 6,
            children: [
              IconButton(
                tooltip: 'Назад на 10 секунд',
                icon: const Icon(Icons.replay_10, size: 28),
                onPressed: () => unawaited(desk.skip(-_step)),
              ),
              IconButton.filled(
                tooltip: state.isPlaying ? 'Пауза' : 'Смотреть',
                icon: Icon(state.isPlaying ? Icons.pause : Icons.play_arrow, size: 30),
                onPressed: () => unawaited(desk.tv.toggle()),
              ),
              IconButton(
                tooltip: 'Вперёд на 10 секунд',
                icon: const Icon(Icons.forward_10, size: 28),
                onPressed: () => unawaited(desk.skip(_step)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      desk.film?.title ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      isLost
                          ? 'Телевизор не отвечает'
                          : state.error ?? (state.isLoading ? 'Загружается…' : 'Идёт на телевизоре'),
                      style: TextStyle(
                        fontSize: 13,
                        color: isLost || state.error != null ? AxrMark.red : Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              if (sounds.length > 1)
                PopupMenuButton<String>(
                  tooltip: 'Озвучка',
                  icon: const Icon(Icons.graphic_eq),
                  onSelected: (sound) => unawaited(desk.tv.setSound(sound)),
                  itemBuilder: (_) => [
                    for (final sound in sounds)
                      CheckedPopupMenuItem(value: sound.language, checked: sound.isSelected, child: Text(sound.name)),
                  ],
                ),
              IconButton(tooltip: 'Закончить', icon: const Icon(Icons.stop), onPressed: () => unawaited(desk.stop())),
            ],
          ),
          Row(
            spacing: 10,
            children: [
              Text(Wording.clock(Duration(milliseconds: place.round()))),
              Expanded(
                child: Slider(
                  value: most == 0 ? 0 : place.clamp(0, most),
                  max: most == 0 ? 1 : most,
                  onChanged: most == 0 ? null : (to) => setState(() => _pulled = to),
                  onChangeEnd: (to) {
                    setState(() => _pulled = null);
                    unawaited(desk.tv.seek(Duration(milliseconds: to.round())));
                  },
                ),
              ),
              Text(Wording.clock(length)),
            ],
          ),
        ],
      ),
    );
  }
}
