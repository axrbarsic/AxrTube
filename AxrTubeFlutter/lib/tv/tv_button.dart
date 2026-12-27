import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../look/press.dart';
import '../look/touch.dart';
import 'tv_link.dart';

/// Телевизор, на котором открыт AxrTube. Пока его рядом нет, нет и кнопки.
class TvButton extends StatelessWidget {
  const TvButton({required this.color, this.side = 44, super.key});

  final Color color;
  final double side;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), tv = services.tv;
    return ListenableBuilder(
      listenable: Listenable.merge([tv, services.neighbours?.hasTv]),
      builder: (_, _) {
        if (!tv.isOn && !(services.neighbours?.hasTv.value ?? false)) return const SizedBox.shrink();
        return IconPress(
          tv.isOn ? Icons.connected_tv : Icons.tv,
          label: tv.isOn ? 'Вернуть с телевизора' : 'На телевизор',
          size: 23,
          side: side,
          color: tv.isOn ? Colors.blue : color,
          touch: Touch.act,
          onTap: () => unawaited(services.turnTv()),
        );
      },
    );
  }
}
