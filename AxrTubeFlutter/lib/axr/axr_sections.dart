import 'package:flutter/material.dart';

import '../app/services.dart';
import '../downloads/saves.dart';
import '../settings/rows.dart';
import '../settings/sponsor_screen.dart';

/// Что показывать в боевом режиме. Сам он включается молнией вверху экрана,
/// а вид осциллографа и стенограммы меняют кнопками в плеере.
class CombatSection extends StatelessWidget {
  const CombatSection({required this.services, super.key});

  final Services services;

  @override
  Widget build(BuildContext context) {
    final settings = services.settings;
    return SettingsSection(
      title: 'Боевой режим',
      children: [
        SwitchRow(
          title: 'Мелкие обложки',
          note: 'Картинка за текстом карточки, около 14 КБ на ролик.',
          value: settings.combatCovers,
          onChanged: (isOn) => settings.combatCovers = isOn,
        ),
        SwitchRow(
          title: 'Бегущая стенограмма',
          note: 'Текст под плеером идёт вместе со звуком. Расходует около 3 КБ в минуту.',
          value: settings.spokenTranscript,
          onChanged: (isOn) => settings.spokenTranscript = isOn,
        ),
      ],
    );
  }
}

/// Живые эффекты вне плеера боевого режима.
class EffectsSection extends StatelessWidget {
  const EffectsSection({required this.services, super.key});

  final Services services;

  @override
  Widget build(BuildContext context) {
    final settings = services.settings;
    return SettingsSection(
      title: 'Эффекты',
      children: [
        SwitchRow(
          title: 'Яркие эффекты',
          value: settings.brightEffects,
          onChanged: (isOn) => settings.brightEffects = isOn,
        ),
        if (!services.isDesk)
          SwitchRow(
            title: 'Осциллограф в сохранённом',
            value: settings.savedWave,
            onChanged: (isOn) => settings.savedWave = isOn,
          ),
      ],
    );
  }
}

/// Что вырезаем из YouTube.
class CleanSection extends StatelessWidget {
  const CleanSection({required this.services, super.key});

  final Services services;

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: 'Реклама и вставки',
    children: [
      const SettingsRow(title: 'Реклама блокируется всегда', icon: Icons.verified_user, color: Color(0xFF34C759)),
      LinkRow(title: 'SponsorBlock', onTap: () => services.pages.open(const SponsorScreen())),
    ],
  );
}

/// Загрузки и новинки, которые качаются сами.
class SavedSection extends StatelessWidget {
  const SavedSection({required this.services, super.key});

  final Services services;

  @override
  Widget build(BuildContext context) {
    final skipped = services.fresh.skipped.length;
    return StatefulBuilder(
      builder: (context, setState) => SettingsSection(
        title: 'Загрузки',
        note:
            '«Сохранить» кладёт ролик в «Смотреть позже» и на телефон. Новые ролики из «Смотреть позже» '
            'с других устройств скачиваются сами, последние ${Saves.autoLimit}. Новинки подписок: на безлимитном Wi-Fi '
            'заранее качается только звук, около 10 МБ за полчаса. Он удаляется сам после прослушивания или через неделю. '
            'Видео только по Wi-Fi: на сотовой сети сохранённые ролики с картинкой ждут Wi-Fi, а «только звук» качаются сразу. '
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
            title: 'Видео только по Wi-Fi',
            value: services.settings.filmsNeedWifi,
            onChanged: (isOn) => services.settings.filmsNeedWifi = isOn,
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
        ],
      ),
    );
  }
}
