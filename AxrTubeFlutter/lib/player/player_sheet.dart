import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';

import '../app/services.dart';
import '../cinema/cinema_file.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../settings/settings.dart';
import '../speech/speech_screen.dart';
import '../transcript/captions_model.dart';
import '../transcript/transcript_screen.dart';
import 'playback.dart';
import 'player.dart';
import 'sleep_timer.dart';

/// Панель снизу поверх видео: ролик под ней играет дальше.
Future<void> _open(BuildContext context, List<Widget> Function(BuildContext context) rows, {String? title}) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      barrierColor: const Color(0x73000000),
      constraints: const BoxConstraints(maxWidth: 600),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (sheet) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.9),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(color: Look.of(sheet).divider, borderRadius: BorderRadius.circular(2)),
            ),
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            Flexible(
              child: ListenableBuilder(
                listenable: Listenable.merge([Scope.of(sheet).settings, Scope.of(sheet).playback]),
                builder: (sheet, _) => ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.only(bottom: 20 + MediaQuery.viewPaddingOf(sheet).bottom),
                  children: rows(sheet),
                ),
              ),
            ),
          ],
        ),
      ),
    );

String _speed(double speed) =>
    speed == 1 ? 'Обычная' : '${'$speed'.replaceFirst(RegExp(r'\.0$'), '').replaceFirst('.', ',')}×';
String _minutes(int? minutes) => minutes == null ? 'Выкл.' : '$minutes мин';

/// Настройки играющего ролика.
void openPlayerSettings(BuildContext context, CaptionsModel captions) {
  final services = Scope.of(context), settings = services.settings, playback = services.playback;
  unawaited(
    _open(context, (sheet) {
      // Следующая панель сменяет эту, а не ложится поверх.
      void then(void Function(BuildContext context) open) {
        Navigator.of(sheet).pop();
        open(context);
      }

      return [
        _Toggle(
          Icons.offline_bolt,
          'Боевой режим',
          value: settings.combatMode,
          onChanged: (isOn) => settings.combatMode = isOn,
        ),
        if (services.dub case final dub? when !isCinema(playback.current?.id))
          _Toggle(
            Icons.record_voice_over_outlined,
            'Русский голос',
            value: settings.russianVoice,
            onChanged: (isOn) {
              if (!isOn || dub.pack.isReady) return dub.turn(isOn: isOn);
              Navigator.of(sheet).pop();
              askForVoice(context, dub);
            },
          ),
        if (!settings.combatMode)
          _Row(
            icon: Icons.tune,
            title: 'Качество',
            value: _quality(settings.quality, playback.state.value.pictures),
            opensMore: true,
            onTap: () => then(_openQuality),
          ),
        if (captions.tracks.isNotEmpty)
          _Row(
            icon: Icons.closed_caption_outlined,
            title: 'Субтитры',
            value: captions.selected?.name ?? 'Выкл.',
            opensMore: true,
            onTap: () => then((context) => openCaptions(context, captions)),
          ),
        _Row(
          icon: Icons.speed,
          title: 'Скорость воспроизведения',
          value: _speed(settings.speed),
          opensMore: true,
          onTap: () => then(_openSpeeds),
        ),
        _Row(
          icon: Icons.bedtime_outlined,
          title: 'Таймер сна',
          value: _minutes(playback.sleep.value),
          opensMore: true,
          onTap: () => then(_openSleepTimer),
        ),
        if (playback.state.value.sounds.length > 1)
          _Row(
            icon: Icons.graphic_eq,
            title: 'Звуковая дорожка',
            value: playback.state.value.sounds.where((track) => track.isSelected).firstOrNull?.name ?? 'Авто',
            opensMore: true,
            onTap: () => then(_openSounds),
          ),
        if (!settings.combatMode)
          _Toggle(
            Icons.headphones,
            'Только звук (экономия трафика)',
            value: playback.isSoundOnly,
            onChanged: (isOn) => unawaited(playback.setPicture(isOn: !isOn)),
          ),
        if (!isCinema(playback.current?.id))
          _Row(
            icon: Icons.format_quote,
            title: 'Текст видео',
            opensMore: true,
            onTap: () => then((context) {
              if (playback.current case final video?) openTranscript(context, video);
            }),
          ),
        _Row(
          icon: Icons.bar_chart,
          title: 'Статистика для сисадминов',
          value: services.stats.isShown ? 'Вкл.' : null,
          onTap: () {
            Navigator.of(sheet).pop();
            services.stats.toggle();
          },
        ),
      ];
    }),
  );
}

void openCaptions(BuildContext context, CaptionsModel captions) => unawaited(
  _open(context, title: 'Субтитры', (sheet) {
    void choose(BuildContext sheet, void Function() action) {
      Navigator.of(sheet).pop();
      action();
    }

    return [
      _Row.choice(
        'Выкл.',
        isChosen: captions.selected == null,
        onTap: () => choose(sheet, () => unawaited(captions.select(null))),
      ),
      for (final track in captions.tracks)
        _Row.choice(
          track.name,
          note: track.isRecognized ? 'Создано автоматически' : null,
          isChosen: captions.selected == track,
          onTap: () => choose(sheet, () => unawaited(captions.select(track))),
        ),
    ];
  }),
);

String _quality(int? height, List<PictureSize> sizes) {
  if (height == null) return 'Авто';
  return '${sizes.where((size) => size.height == height).firstOrNull?.label ?? height}p';
}

void _openQuality(BuildContext context) => unawaited(
  _open(context, title: 'Качество', (sheet) {
    final services = Scope.of(sheet), settings = services.settings;
    void choose(int? height, String toast) {
      settings.quality = height;
      services.toasts.show(toast);
      Navigator.of(sheet).pop();
    }

    return [
      _Row.choice(
        'Автоматически',
        isChosen: settings.quality == null,
        onTap: () => choose(null, 'Качество выбирается автоматически'),
      ),
      for (final size in services.playback.state.value.pictures)
        _Row.choice(
          '${size.label}p',
          isChosen: settings.quality == size.height,
          onTap: () => choose(size.height, '${size.label}p'),
        ),
    ];
  }),
);

void _openSounds(BuildContext context) => unawaited(
  _open(context, title: 'Звуковая дорожка', (sheet) {
    final services = Scope.of(sheet), settings = services.settings;
    final isFilm = isCinema(services.playback.current?.id);
    void choose(String? language) {
      // Номер озвучки годится только этому фильму, язык — всем роликам.
      language != null && isFilm
          ? unawaited(services.playback.player.setSound(language))
          : settings.soundLanguage = language;
      Navigator.of(sheet).pop();
    }

    return [
      if (!isFilm)
        _Row.choice(
          'Русский, если есть',
          note: 'Иначе оригинал',
          isChosen: settings.soundLanguage == null,
          onTap: () => choose(null),
        ),
      for (final track in services.playback.state.value.sounds)
        _Row.choice(
          track.name,
          note: track.isOriginal ? 'Оригинал' : null,
          isChosen: isFilm ? track.isSelected : settings.soundLanguage == track.language,
          onTap: () => choose(track.language),
        ),
    ];
  }),
);

void _openSpeeds(BuildContext context) => unawaited(
  _open(context, title: 'Скорость воспроизведения', (sheet) {
    final settings = Scope.of(sheet).settings;
    return [
      for (final speed in Settings.speeds)
        _Row.choice(
          _speed(speed),
          isChosen: settings.speed == speed,
          onTap: () {
            settings.speed = speed;
            Navigator.of(sheet).pop();
          },
        ),
    ];
  }),
);

void _openSleepTimer(BuildContext context) => unawaited(
  _open(context, title: 'Таймер сна', (sheet) {
    final playback = Scope.of(sheet).playback;
    return [
      for (final minutes in [null, ...SleepTimer.choices])
        _Row.choice(
          _minutes(minutes),
          isChosen: playback.sleep.value == minutes,
          onTap: () {
            playback.sleep.set(minutes, () => unawaited(playback.pause()));
            Navigator.of(sheet).pop();
          },
        ),
    ];
  }),
);

/// Строка панели: значок или галочка, название и значение.
class _Row extends StatelessWidget {
  const _Row({required this.title, required this.onTap, this.icon, this.value, this.opensMore = false}) : note = null;

  const _Row.choice(this.title, {required bool isChosen, required this.onTap, this.note})
    : icon = isChosen ? Icons.check : null,
      value = null,
      opensMore = false;

  final IconData? icon;
  final String title;
  final String? note, value;
  final bool opensMore;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Press(
      squeezes: false,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 50),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          children: [
            SizedBox(width: 24, child: icon == null ? null : Icon(icon, size: 22, color: look.primary)),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15)),
                  if (note != null) Text(note!, style: TextStyle(fontSize: 12, color: look.secondary)),
                ],
              ),
            ),
            if (value != null) Text(value!, maxLines: 1, style: TextStyle(fontSize: 14, color: look.secondary)),
            if (opensMore) Icon(Icons.chevron_right, size: 20, color: look.secondary),
          ],
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle(this.icon, this.title, {required this.value, required this.onChanged});

  final IconData icon;
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Container(
      constraints: const BoxConstraints(minHeight: 50),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          SizedBox(width: 24, child: Icon(icon, size: 22, color: Look.of(context).primary)),
          const SizedBox(width: 18),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 15))),
          CupertinoSwitch(value: value, activeTrackColor: Look.of(context).accent, onChanged: onChanged),
        ],
      ),
    ),
  );
}
