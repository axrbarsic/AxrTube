import 'package:flutter/material.dart';

import '../app/services.dart';
import '../home/chrome.dart';
import 'axr_sections.dart';

/// Настройки своих функций: на самой вкладке «AXR» только входы, все переключатели здесь.
class AxrSettingsScreen extends StatelessWidget {
  const AxrSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context);
    return SubPage(
      title: 'Настройки AXR',
      builder: (context, insets) => ListenableBuilder(
        listenable: Listenable.merge([services.settings, services.library, services.saves]),
        builder: (context, _) => ListView(
          padding: insets.copyWith(bottom: insets.bottom + 24),
          children: [
            CombatSection(services: services),
            EffectsSection(services: services),
            CleanSection(services: services),
            SavedSection(services: services),
          ],
        ),
      ),
    );
  }
}
