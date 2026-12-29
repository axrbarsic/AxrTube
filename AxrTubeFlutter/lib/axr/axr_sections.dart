import 'package:flutter/material.dart';

import '../app/services.dart';
import '../downloads/saves.dart';
import '../effects/scope_style.dart';
import '../look/look.dart';
import '../settings/rows.dart';
import '../settings/sponsor_screen.dart';
import '../transcript/transcript_style.dart';

/// Боевой режим: только звук и минимум трафика.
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
      ],
    );
  }
}

/// Живые эффекты и бегущая стенограмма.
class EffectsSection extends StatelessWidget {
  const EffectsSection({required this.services, super.key});

  final Services services;

  @override
  Widget build(BuildContext context) {
    final settings = services.settings, look = Look.of(context);
    return SettingsSection(
      title: 'Эффекты',
      children: [
        if (!services.isDesk)
          SwitchRow(
            title: 'Бегущая стенограмма',
            note: 'В боевом режиме текст под плеером идёт вместе со звуком. Расходует около 3 КБ в минуту.',
            value: settings.spokenTranscript,
            onChanged: (isOn) => settings.spokenTranscript = isOn,
          ),
        if (!services.isDesk && settings.spokenTranscript)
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
        if (!services.isDesk)
          SwitchRow(
            title: 'Осциллограф в сохранённом',
            value: settings.savedWave,
            onChanged: (isOn) => settings.savedWave = isOn,
          ),
        if (look.isMatrix)
          SwitchRow(
            title: 'Зелёные обложки',
            note: 'Выключите, чтобы обложки роликов были в своих цветах.',
            value: settings.greenCovers,
            onChanged: (isOn) => settings.greenCovers = isOn,
          ),
      ],
    );
  }
}

/// Что вырезаем из YouTube.
class FeedSection extends StatelessWidget {
  const FeedSection({required this.services, super.key});

  final Services services;

  @override
  Widget build(BuildContext context) {
    final settings = services.settings;
    return SettingsSection(
      title: 'Без лишнего',
      children: [
        const SettingsRow(title: 'Реклама блокируется всегда', icon: Icons.verified_user, color: Color(0xFF34C759)),
        LinkRow(title: 'SponsorBlock', onTap: () => services.pages.open(const SponsorScreen())),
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
        ],
      ),
    );
  }
}
