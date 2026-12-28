import 'dart:async';

import 'package:flutter/material.dart';

import '../account/sign_in_screen.dart';
import '../app/services.dart';
import '../app/version.dart';
import '../downloads/saves.dart';
import '../home/chrome.dart';
import '../journal/journal_screen.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../transcript/transcript_style.dart';
import 'network_section.dart';
import 'rows.dart';
import 'settings.dart';
import 'sponsor_screen.dart';
import 'storage_screen.dart';

String speedTitle(double speed) =>
    speed == 1 ? 'Обычная' : '${'$speed'.replaceFirst(RegExp(r'\.0$'), '').replaceFirst('.', ',')}×';

/// Настройки в порядке версии для iPhone. Здесь только то, что уже работает.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context);
    return SubPage(
      title: 'Настройки',
      builder: (context, insets) => ListenableBuilder(
        listenable: Listenable.merge([
          services.settings,
          services.account,
          services.profile,
          services.library,
          services.saves,
        ]),
        builder: (context, _) => ListView(
          padding: insets.copyWith(bottom: insets.bottom + 24),
          children: [
            _account(context, services),
            _general(context, services),
            _playback(services),
            if (!services.isDesk) ...[NetworkSection(settings: services.settings), _saved(services)],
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
        if (look.isMatrix)
          SwitchRow(
            title: 'Зелёные обложки',
            note: 'Выключите, чтобы обложки роликов были в своих цветах.',
            value: settings.greenCovers,
            onChanged: (isOn) => settings.greenCovers = isOn,
          ),
        if (isPhone)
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
        if (isPhone)
          SwitchRow(
            title: 'Бегущая стенограмма',
            note: 'В боевом режиме текст под плеером идёт вместе со звуком. Расходует около 3 КБ в минуту.',
            value: settings.spokenTranscript,
            onChanged: (isOn) => settings.spokenTranscript = isOn,
          ),
        if (isPhone && settings.spokenTranscript)
          ChoiceRow(
            title: 'Вид стенограммы',
            value: settings.transcriptStyle,
            options: {for (final style in TranscriptStyle.offered) style: style.title},
            onChanged: (style) => settings.transcriptStyle = style,
          ),
        SwitchRow(
          title: 'Яркие эффекты',
          value: settings.brightEffects,
          onChanged: (isOn) => settings.brightEffects = isOn,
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
        if (isPhone)
          SwitchRow(
            title: 'Осциллограф в сохранённом',
            value: settings.savedWave,
            onChanged: (isOn) => settings.savedWave = isOn,
          ),
      ],
    );
  }

  Widget _saved(Services services) {
    final skipped = services.fresh.skipped.length;
    return StatefulBuilder(
      builder: (context, setState) => SettingsSection(
        title: 'Сохранённое',
        note:
            '«Сохранить» кладёт ролик в «Смотреть позже» и на телефон. Новые ролики из «Смотреть позже» '
            'с других устройств скачиваются сами, последние ${Saves.autoLimit}. Новинки подписок: на безлимитном Wi-Fi '
            'заранее качается только звук, около 10 МБ за полчаса. Он удаляется сам после прослушивания или через неделю. '
            'Телефоны с одним аккаунтом в одном Wi-Fi делят загрузку и берут друг у друга готовое, минуя YouTube.',
        children: [
          SwitchRow(
            title: 'Скачивать «Смотреть позже»',
            value: services.saves.downloadsWatchLater,
            onChanged: (isOn) => services.saves.downloadsWatchLater = isOn,
          ),
          SwitchRow(
            title: 'Удалять после просмотра',
            value: services.settings.deletesWatched,
            onChanged: (isOn) => services.settings.deletesWatched = isOn,
          ),
          SwitchRow(
            title: 'Новинки подписок по Wi-Fi',
            value: services.fresh.isOn,
            onChanged: (isOn) => setState(() => services.fresh.isOn = isOn),
          ),
          SwitchRow(
            title: 'Делить загрузку с другим телефоном',
            value: services.settings.sharesDownloads,
            onChanged: (isOn) => services.settings.sharesDownloads = isOn,
          ),
          if (services.fresh.isOn && skipped > 0)
            ActionRow(
              title: 'Снова качать все каналы (пропускаются: $skipped)',
              onTap: () => setState(services.fresh.skipNone),
            ),
          const StorageRow(),
        ],
      ),
    );
  }

  Widget _app(Services services) {
    const green = Color(0xFF34C759);
    final settings = services.settings;
    return Column(
      children: [
        SettingsSection(
          title: 'AxrTube',
          children: [
            const SettingsRow(title: 'Реклама блокируется всегда', icon: Icons.verified_user, color: green),
            LinkRow(title: 'SponsorBlock', onTap: () => services.pages.open(const SponsorScreen())),
          ],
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
