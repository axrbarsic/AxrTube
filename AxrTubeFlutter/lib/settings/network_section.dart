import 'package:flutter/material.dart';

import 'rows.dart';
import 'settings.dart';

/// «Сеть и трафик»: всё, что решает, сколько качать. Боевой режим лежит на вкладке «AXR».
class NetworkSection extends StatelessWidget {
  const NetworkSection({required this.settings, super.key});

  final Settings settings;

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: 'Сеть и трафик',
    note:
        'Экономия трафика: ролики идут только звуком (около 1 МБ в минуту), картинку для отдельного ролика '
        'включает «Включить видео» в плеере. Видео только по Wi-Fi: на сотовой сети сохранённые ролики с видео ждут '
        'Wi-Fi, а «только звук» качаются сразу. Загружать следующее видео: когда текущий ролик уже в кэше, заранее '
        'качается первая минута следующего из «Далее».',
    children: [
      ChoiceRow(
        title: 'Экономия трафика',
        value: settings.dataSaver,
        options: {for (final mode in DataSaver.values) mode: mode.title},
        onChanged: (mode) => settings.dataSaver = mode,
      ),
      SwitchRow(
        title: 'Видео только по Wi-Fi',
        value: settings.filmsNeedWifi,
        onChanged: (isOn) => settings.filmsNeedWifi = isOn,
      ),
      SwitchRow(
        title: 'Загружать следующее видео',
        value: settings.preparesNext,
        onChanged: (isOn) => settings.preparesNext = isOn,
      ),
    ],
  );
}
