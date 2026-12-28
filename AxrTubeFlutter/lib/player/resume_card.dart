import 'dart:async';

import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../cinema/cinema_file.dart';
import '../feed/wording.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../look/touch.dart';
import 'mini_player.dart';

/// При запуске на месте свёрнутого ролика: одним касанием вернуться к последнему, что смотрели.
class ResumeCard extends StatelessWidget {
  const ResumeCard({super.key});

  void _resume(BuildContext context) {
    final services = Scope.of(context), films = services.films;
    unawaited(
      services.recent.last.resume(
        (id) async => await films?.resume(id) ?? false,
        onOpened: () {
          if (context.mounted && !services.tv.isOn) openPlayer(context);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), last = services.recent.last, films = services.films;
    final look = Look.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([last, films]),
      builder: (context, _) {
        final video = last.offer;
        if (video == null) return const SizedBox(height: MiniPlayer.height);
        final all = last.length.inMilliseconds, at = Wording.clock(last.position);
        return SizedBox(
          height: MiniPlayer.height,
          child: Column(
            children: [
              SizedBox(
                height: 4,
                width: double.infinity,
                child: ColoredBox(
                  color: look.track,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: all == 0 ? 0 : (last.position.inMilliseconds / all).clamp(0, 1).toDouble(),
                    child: const ColoredBox(color: Look.played, child: SizedBox.expand()),
                  ),
                ),
              ),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: Press(
                        label: 'Продолжить: ${video.title}',
                        squeezes: false,
                        touch: Touch.act,
                        onTap: () => _resume(context),
                        child: Row(
                          spacing: 10,
                          children: [
                            SizedBox(
                              width: 107,
                              height: 60,
                              child: ColoredBox(
                                color: look.placeholder,
                                child: isCinema(video.id)
                                    ? Icon(Icons.movie_outlined, size: 28, color: look.secondary)
                                    : Picture(video.covers, isCover: true),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 2,
                                children: [
                                  Text(
                                    films?.work ??
                                        (all == 0
                                            ? 'Продолжить с $at'
                                            : 'Продолжить с $at из ${Wording.clock(last.length)}'),
                                    maxLines: 1,
                                    style: TextStyle(fontSize: 12, color: look.secondary),
                                  ),
                                  Text(
                                    video.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: look.primary),
                                  ),
                                ],
                              ),
                            ),
                            Icon(Icons.play_arrow, size: 28, color: look.primary),
                          ],
                        ),
                      ),
                    ),
                    IconPress(
                      Icons.close,
                      label: 'Не продолжать',
                      size: 23,
                      side: 48,
                      color: look.primary,
                      touch: Touch.act,
                      onTap: last.dismiss,
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
