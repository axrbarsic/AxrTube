import 'package:flutter/material.dart';

import '../effects/scope_style.dart';
import '../look/look.dart';
import 'rows.dart';
import 'settings.dart';

/// «Сеть и трафик»: боевой режим и всё, что решает, сколько качать.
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
      SwitchRow(
        title: 'Боевой режим',
        icon: Icons.offline_bolt,
        color: Look.of(context).accent,
        value: settings.combatMode,
        onChanged: (isOn) => settings.combatMode = isOn,
      ),
      SwitchRow(
        title: 'Обложки в боевом режиме',
        note: 'Мелкая картинка за текстом карточки, около 14 КБ на ролик.',
        value: settings.combatCovers,
        onChanged: (isOn) => settings.combatCovers = isOn,
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Text(
          'Только звук на любой сети. Без видеопотока и предзагрузки следующих роликов. '
          'После выключения вернутся обычные настройки.',
          style: TextStyle(fontSize: 13, color: Look.of(context).secondary),
        ),
      ),
      ChoiceRow(
        title: 'Осциллограф боевого режима',
        value: settings.scopeStyle,
        options: {for (final style in ScopeStyle.values) style: style.title},
        onChanged: (style) => settings.scopeStyle = style,
      ),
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
