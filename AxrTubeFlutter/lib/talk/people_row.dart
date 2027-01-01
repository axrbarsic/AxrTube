import 'dart:async';

import 'package:flutter/material.dart';

import '../crowd/crowd.dart';
import '../look/dialogs.dart';
import '../settings/rows.dart';

/// Переключатель, которому нужна модель «кто говорит»: сначала спрашивает про закачку.
class PeopleRow extends StatelessWidget {
  const PeopleRow({
    required this.title,
    required this.note,
    required this.crowd,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final String title, note;
  final Crowd crowd;
  final bool value;
  final ValueChanged<bool> onChanged;

  Future<void> _turn(BuildContext context, {required bool isOn}) async {
    if (isOn && crowd.isBroken) crowd.forgive();
    if (isOn && !crowd.isReady) {
      final isSure = await askBelow<bool>(
        context,
        title: 'Скачать распознавание людей? ${(crowd.missing / 1000000).ceil()} МБ, один раз.',
        choices: [('Скачать и включить', true)],
        cancel: 'Не сейчас',
        isDangerous: false,
      );
      if (!(isSure ?? false)) return;
      unawaited(crowd.prepare());
    }
    onChanged(isOn);
  }

  @override
  Widget build(BuildContext context) => SwitchRow(
    title: title,
    note: switch (crowd) {
      Crowd(isHere: false) => 'Этот телефон не подходит',
      Crowd(isBroken: true) => 'В прошлый раз приложение здесь закрылось. Включите, чтобы попробовать ещё раз',
      Crowd(:final part?) => 'Скачиваю: ${(part * 100).floor()}%',
      _ => note,
    },
    value: value && crowd.isFit,
    onChanged: (isOn) => crowd.isHere ? unawaited(_turn(context, isOn: isOn)) : null,
  );
}
