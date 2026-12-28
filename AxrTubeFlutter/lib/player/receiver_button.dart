import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../tv/axr_mark.dart';
import 'playback.dart';
import 'receiver.dart';

/// Значок над лентой. Системное окно здесь мешало бы прокрутке, поэтому значок свой, а список тот же.
class ReceiverIcon extends StatelessWidget {
  const ReceiverIcon({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Platform.isIOS) return const SizedBox.shrink();
    final services = Scope.of(context), player = services.playback.player, look = Look.of(context);
    return ValueListenableBuilder(
      valueListenable: services.playback.state,
      builder: (_, state, _) => IconPress(
        Icons.airplay,
        label: 'Трансляция',
        size: 23,
        color: (state.receiver?.isChosen ?? false) && !state.receiver!.isApp ? Colors.blue : look.primary,
        onTap: () async {
          if (!await player.chooseReceiver()) services.toasts.show('Откройте ролик: кнопка трансляции есть в плеере');
        },
      ),
    );
  }
}

/// Системная кнопка выбора телевизора в плеере. На Android её нет.
class ReceiverButton extends StatelessWidget {
  const ReceiverButton({required this.color, this.size = 44, super.key});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    if (!Platform.isIOS && !isMac) return const SizedBox.shrink();
    final tint = color.toARGB32();
    if (isMac) {
      return SizedBox.square(
        dimension: size,
        child: Padding(
          padding: EdgeInsets.all(size * 0.2),
          child: AppKitView(
            key: ValueKey(tint),
            viewType: 'axrtube/receivers',
            creationParams: tint,
            creationParamsCodec: const StandardMessageCodec(),
          ),
        ),
      );
    }
    return SizedBox.square(
      dimension: size,
      child: UiKitView(
        key: ValueKey(tint),
        viewType: 'axrtube/receivers',
        creationParams: tint,
        creationParamsCodec: const StandardMessageCodec(),
        gestureRecognizers: const {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
      ),
    );
  }
}

/// Что сейчас с телевизором; если не вышло, одним касанием попробовать снова.
class ReceiverNote extends StatelessWidget {
  const ReceiverNote({required this.playback, super.key});

  final Playback playback;

  @override
  Widget build(BuildContext context) {
    final receiver = playback.state.value.receiver, text = receiver?.text;
    if (receiver == null || text == null) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
        child: IgnorePointer(
          ignoring: !receiver.canRetry,
          child: Press(
            touch: Touch.act,
            squeezes: false,
            onTap: () => unawaited(playback.player.retryReceiver()),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 14),
              decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(18)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  if (receiver.isApp)
                    AxrMark(color: Colors.white, isOn: receiver.stage == ReceiverStage.playing, height: 18)
                  else
                    const Icon(Icons.airplay, size: 16, color: Colors.white),
                  Flexible(
                    child: Text(
                      receiver.canRetry ? '$text · Повторить' : text,
                      maxLines: 2,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
