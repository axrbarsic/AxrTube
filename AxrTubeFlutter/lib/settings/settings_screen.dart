import 'dart:async';

import 'package:flutter/material.dart';

import '../account/sign_in_screen.dart';
import '../app/services.dart';
import '../app/version.dart';
import '../axr/axr_sections.dart';
import '../axr/axr_settings.dart';
import '../home/chrome.dart';
import '../journal/journal_screen.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import 'network_section.dart';
import 'rows.dart';
import 'settings.dart';

String speedTitle(double speed) =>
    speed == 1 ? 'Обычная' : '${'$speed'.replaceFirst(RegExp(r'\.0$'), '').replaceFirst('.', ',')}×';

/// Обычные настройки, как в YouTube. На телефоне своё лежит в «Настройках AXR», на Mac остаётся здесь.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context);
    return SubPage(
      title: 'Настройки',
      builder: (context, insets) => ListenableBuilder(
        listenable: Listenable.merge([services.settings, services.account, services.profile]),
        builder: (context, _) => ListView(
          padding: insets.copyWith(bottom: insets.bottom + 24),
          children: [
            _account(context, services),
            _general(context, services),
            _playback(services),
            if (services.isDesk) ...[FeedSection(services: services), EffectsSection(services: services)],
            if (!services.isDesk) ...[NetworkSection(settings: services.settings)],
            _app(services),
          ],
        ),
      ),
    );
  }

  Widget _account(BuildContext context, Services services) => SettingsSection(
    title: 'Аккаунт',
    children: services.account.isSignedIn
        ? [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                spacing: 12,
                children: [
                  Avatar(title: services.profile.name, size: 40, link: services.profile.picture),
                  Expanded(child: Text(services.profile.name, style: const TextStyle(fontSize: 17))),
                ],
              ),
            ),
            ActionRow(title: 'Выйти', isDangerous: true, onTap: () => unawaited(services.account.signOut())),
          ]
        : [ActionRow(title: 'Войти в аккаунт', onTap: () => openSignIn(context))],
  );

  Widget _general(BuildContext context, Services services) {
    final settings = services.settings, isPhone = !services.isDesk;
    final look = Look.of(context);
    final now = settings.appearance ?? (look.isDark ? Appearance.dark : Appearance.light);
    return SettingsSection(
      title: 'Общие',
      children: [
        ChoiceRow(
          title: 'Оформление',
          value: now,
          options: {for (final theme in Appearance.values) theme: theme.title},
          onChanged: (theme) => settings.appearance = theme,
        ),
        // В боевом режиме Shorts нет вовсе: переключатель там ничего бы не менял.
        if (isPhone && !settings.combatMode)
          SwitchRow(
            title: 'Показывать Shorts',
            value: settings.showShorts,
            onChanged: (isOn) => settings.showShorts = isOn,
          ),
      ],
    );
  }

  Widget _playback(Services services) {
    final settings = services.settings, isPhone = !services.isDesk;
    return SettingsSection(
      title: 'Воспроизведение',
      children: [
        SwitchRow(
          title: 'Автовоспроизведение',
          value: settings.autoplay,
          onChanged: (isOn) => settings.autoplay = isOn,
        ),
        ChoiceRow(
          title: 'Качество видео',
          value: settings.quality ?? 0,
          options: {0: 'Авто', for (final height in Settings.qualities) height: '${height}p'},
          onChanged: (height) => settings.quality = height == 0 ? null : height,
        ),
        ChoiceRow(
          title: 'Скорость по умолчанию',
          value: settings.speed,
          options: {for (final speed in Settings.speeds) speed: speedTitle(speed)},
          onChanged: (speed) => settings.speed = speed,
        ),
        if (isPhone)
          SwitchRow(
            title: 'Фоновое воспроизведение',
            value: settings.playsInBackground,
            onChanged: (isOn) => settings.playsInBackground = isOn,
          ),
        SwitchRow(
          title: 'Картинка в картинке',
          value: settings.allowsFloating,
          onChanged: (isOn) => settings.allowsFloating = isOn,
        ),
      ],
    );
  }

  Widget _app(Services services) {
    final settings = services.settings;
    return Column(
      children: [
        if (!services.isDesk)
          SettingsSection(
            title: 'AXR',
            children: [LinkRow(title: 'Настройки AXR', onTap: () => services.pages.open(const AxrSettingsScreen()))],
          ),
        SettingsSection(
          title: 'Конфиденциальность',
          children: [
            ChoiceRow(
              title: 'История просмотра',
              value: settings.keepsHistory,
              options: const {true: 'Сохранять', false: 'Не сохранять'},
              onChanged: (isOn) => settings.keepsHistory = isOn,
            ),
          ],
        ),
        SettingsSection(
          title: 'О приложении',
          children: [
            const SettingsRow(
              title: 'Версия',
              trailing: Text(appVersion, style: TextStyle(fontSize: 17)),
            ),
            LinkRow(title: 'Журнал', onTap: () => services.pages.open(const JournalScreen())),
            SwitchRow(
              title: 'Счётчик кадров в плеере',
              note: 'Нужен, пока версия на Flutter пробная: показывает, держит ли эффект частоту экрана.',
              value: settings.showsFrames,
              onChanged: (isOn) => settings.showsFrames = isOn,
            ),
            LinkRow(
              title: 'Лицензии',
              onTap: () => unawaited(
                services.device.openPage(Uri.parse('https://github.com/axrbarsic/AxrTube/blob/alex-personal/LICENSE')),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
