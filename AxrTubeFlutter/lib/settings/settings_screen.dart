import 'dart:async';

import 'package:flutter/material.dart';

import '../account/sign_in_screen.dart';
import '../app/services.dart';
import '../app/version.dart';
import '../downloads/saves.dart';
import '../effects/scope_style.dart';
import '../feed/wording.dart';
import '../home/chrome.dart';
import '../journal/journal_screen.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../transcript/transcript_style.dart';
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
            _general(context, services.settings),
            _playback(services.settings),
            _network(context, services.settings),
            _saved(services),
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

  Widget _general(BuildContext context, Settings settings) {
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
        SwitchRow(
          title: 'Показывать Shorts',
          value: settings.showShorts,
          onChanged: (isOn) => settings.showShorts = isOn,
        ),
        SwitchRow(
          title: 'Показывать фильмы YouTube',
          note: 'Платные, по подписке и бесплатные с рекламой. Обычные ролики видны всегда.',
          value: settings.showMovies,
          onChanged: (isOn) => settings.showMovies = isOn,
        ),
        SwitchRow(
          title: 'Скрывать просмотренное',
          note: 'Ролики, досмотренные до конца, исчезают с Главной и из подписок. В истории они остаются.',
          value: settings.hideWatched,
          onChanged: (isOn) => settings.hideWatched = isOn,
        ),
        SwitchRow(
          title: 'Бегущая стенограмма',
          note: 'В боевом режиме текст под плеером идёт вместе со звуком. Расходует около 3 КБ в минуту.',
          value: settings.spokenTranscript,
          onChanged: (isOn) => settings.spokenTranscript = isOn,
        ),
        if (settings.spokenTranscript)
          ChoiceRow(
            title: 'Вид стенограммы',
            value: settings.transcriptStyle,
            options: {for (final style in TranscriptStyle.values) style: style.title},
            onChanged: (style) => settings.transcriptStyle = style,
          ),
      ],
    );
  }

  Widget _playback(Settings settings) => SettingsSection(
    title: 'Воспроизведение',
    children: [
      SwitchRow(title: 'Автовоспроизведение', value: settings.autoplay, onChanged: (isOn) => settings.autoplay = isOn),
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
      SwitchRow(
        title: 'Картинка в картинке',
        value: settings.allowsFloating,
        onChanged: (isOn) => settings.allowsFloating = isOn,
      ),
    ],
  );

  Widget _network(BuildContext context, Settings settings) => SettingsSection(
    title: 'Сеть и трафик',
    note:
        'Экономия трафика: ролики идут только звуком (около 1 МБ в минуту), картинку для отдельного ролика '
        'включает «Включить видео» в плеере. Видео только по Wi-Fi: на сотовой сети сохранённые ролики с видео ждут '
        'Wi-Fi, а «только звук» качаются сразу.',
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
          'Только звук на любой сети, без видеопотока. После выключения вернутся обычные настройки.',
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
    ],
  );

  Widget _saved(Services services) {
    final skipped = services.fresh.skipped.length;
    return StatefulBuilder(
      builder: (context, setState) => SettingsSection(
        title: 'Сохранённое',
        note:
            '«Сохранить» кладёт ролик в «Смотреть позже» и на телефон. Новые ролики из «Смотреть позже» '
            'с других устройств скачиваются сами, последние ${Saves.autoLimit}. Новинки подписок: на безлимитном Wi-Fi '
            'заранее качается только звук, около 10 МБ за полчаса. Он удаляется сам после прослушивания или через неделю.',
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
          if (services.fresh.isOn && skipped > 0)
            ActionRow(
              title: 'Снова качать все каналы (пропускаются: $skipped)',
              onTap: () => setState(services.fresh.skipNone),
            ),
          LinkRow(
            title: 'Хранилище',
            value: Wording.bytes(services.library.size),
            onTap: () => services.pages.open(const StorageScreen()),
          ),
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
              note: 'Нужен, пока версия для Android пробная: показывает, держит ли эффект частоту экрана.',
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
