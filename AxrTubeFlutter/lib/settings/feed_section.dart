import 'package:flutter/material.dart';

import 'rows.dart';
import 'settings.dart';

/// Что показывать в лентах: всё об этом в одном месте.
class FeedSection extends StatelessWidget {
  const FeedSection({required this.settings, required this.hasShorts, super.key});

  final Settings settings;

  /// На Mac и в боевом режиме Shorts нет вовсе: переключатель там ничего бы не менял.
  final bool hasShorts;

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: 'Лента',
    children: [
      if (hasShorts)
        SwitchRow(
          title: 'Показывать Shorts',
          value: settings.showShorts,
          onChanged: (isOn) => settings.showShorts = isOn,
        ),
      SwitchRow(
        title: 'Показывать фильмы',
        note: 'И из каталога YouTube, и целые фильмы от обычных каналов на Главной. Каналы из подписок видны всегда.',
        value: settings.showMovies,
        onChanged: (isOn) => settings.showMovies = isOn,
      ),
      SwitchRow(
        title: 'Скрывать просмотренное',
        note: 'Ролики, досмотренные до конца, исчезают с Главной и из подписок. В истории они остаются.',
        value: settings.hideWatched,
        onChanged: (isOn) => settings.hideWatched = isOn,
      ),
    ],
  );
}
