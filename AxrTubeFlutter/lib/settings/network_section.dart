import 'package:flutter/material.dart';

import 'rows.dart';
import 'settings.dart';

/// «Сеть и трафик»: сколько качать при просмотре. Загрузки лежат в «Настройках AXR».
class NetworkSection extends StatelessWidget {
  const NetworkSection({required this.settings, super.key});

  final Settings settings;

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: 'Сеть и трафик',
    note:
        'Экономия трафика: ролики идут только звуком (около 1 МБ в минуту), картинку для отдельного ролика '
        'включает «Включить видео» в плеере. Загружать следующее видео: когда текущий ролик уже в кэше, заранее '
        'качается первая минута следующего из «Далее».',
    children: [
      ChoiceRow(
        title: 'Экономия трафика',
        value: settings.dataSaver,
        options: {for (final mode in DataSaver.values) mode: mode.title},
        onChanged: (mode) => settings.dataSaver = mode,
      ),
      SwitchRow(
        title: 'Загружать следующее видео',
        value: settings.preparesNext,
        onChanged: (isOn) => settings.preparesNext = isOn,
      ),
    ],
  );
}
