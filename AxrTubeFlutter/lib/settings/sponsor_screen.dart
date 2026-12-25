import 'package:flutter/material.dart';

import '../app/services.dart';
import '../home/chrome.dart';
import '../look/look.dart';
import '../player/sponsors.dart';
import 'rows.dart';

/// SponsorBlock: что делать с каждым видом вставок.
class SponsorScreen extends StatelessWidget {
  const SponsorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), settings = services.settings;
    return SubPage(
      title: 'SponsorBlock',
      builder: (context, insets) => ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListView(
          padding: insets.copyWith(bottom: insets.bottom + 24),
          children: [
            SettingsSection(
              note: 'Пропускает спонсорские вставки и другие сегменты, отмеченные сообществом.',
              children: [
                SwitchRow(
                  title: 'SponsorBlock',
                  value: settings.skipsSponsors,
                  onChanged: (isOn) => settings.skipsSponsors = isOn,
                ),
              ],
            ),
            if (settings.skipsSponsors) ...[
              SettingsSection(
                title: 'Категории',
                children: [
                  for (final kind in SponsorKind.values)
                    ChoiceRow(
                      title: kind.title,
                      dot: Color(kind.color),
                      value: settings.sponsorAction(kind),
                      options: {for (final action in SponsorAction.values) action: action.title},
                      onChanged: (action) => settings.setSponsorAction(kind, action),
                    ),
                ],
              ),
              SettingsSection(
                children: [
                  ChoiceRow(
                    title: 'Минимальная длина',
                    value: settings.shortestSponsor,
                    options: const {0: 'Любая', 1: '1 с', 2: '2 с', 5: '5 с', 10: '10 с'},
                    onChanged: (seconds) => settings.shortestSponsor = seconds,
                  ),
                  LinkRow(
                    title: 'Исключённые каналы (${settings.sponsorExceptions.length})',
                    onTap: () => services.pages.open(const _Exceptions()),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Каналы, у которых вставки не пропускаются.
class _Exceptions extends StatelessWidget {
  const _Exceptions();

  @override
  Widget build(BuildContext context) {
    final settings = Scope.of(context).settings;
    return SubPage(
      title: 'Каналы-исключения',
      builder: (context, insets) => ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final channels = settings.sponsorExceptions.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
          if (channels.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    Icon(Icons.person_remove_outlined, size: 48, color: Look.of(context).secondary),
                    const Text('Исключений нет', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    Text(
                      'Чтобы добавить канал, откройте его и выключите «Пропускать рекламные вставки» в меню.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: Look.of(context).secondary),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView(
            padding: insets,
            children: [
              SettingsSection(
                children: [
                  for (final MapEntry(key: id, value: title) in channels)
                    SettingsRow(
                      title: title,
                      trailing: IconButton(
                        icon: const Icon(Icons.remove_circle, color: Color(0xFFFF453A)),
                        tooltip: 'Убрать из исключений: $title',
                        onPressed: () => settings.setSponsorException(id, null),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
