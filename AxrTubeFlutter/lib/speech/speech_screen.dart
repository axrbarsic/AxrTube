import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../dub/dub.dart';
import '../dub/voices.dart';
import '../home/chrome.dart';
import '../look/dialogs.dart';
import '../settings/rows.dart';
import '../talk/talk_desk.dart';
import 'packs_section.dart';
import 'people_row.dart';

/// Голоса ещё нет на телефоне: спрашиваем, прежде чем тратить трафик.
void askForVoice(BuildContext context, Dub dub) => unawaited(() async {
  final isSure = await askBelow<bool>(
    context,
    title: 'Скачать русский голос? ${megabytes(dub.packs.basic)}, один раз. Потом он работает без интернета.',
    choices: [('Скачать и включить', true)],
    cancel: 'Не сейчас',
    isDangerous: false,
  );
  if (!(isSure ?? false)) return;
  dub.turn(isOn: true);
  unawaited(dub.packs.fetchBasic());
}());

/// «Голос и перевод»: всё о речи в одном месте — ролики, голос, переводчик и нейросети для них.
class SpeechScreen extends StatelessWidget {
  const SpeechScreen({super.key});

  static String? _state(DubStage stage) => switch (stage) {
    DubStage.idle => null,
    DubStage.preparing => 'Готовлю голос…',
    DubStage.fetching => 'Докачиваю переводчик',
    DubStage.hearing => 'Субтитров нет, слушаю ролик сам',
    DubStage.speaking => 'Говорит по-русски',
    DubStage.noText => 'Речь этого ролика не вышло разобрать или перевести, звучит оригинал',
    DubStage.native => 'Этот ролик и так на русском',
    DubStage.slow => 'Телефон не успевает, часть фраз пропускается',
    DubStage.failed => 'Голос не запустился, звучит оригинал',
  };

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), dub = services.dub!, settings = services.settings, talk = services.talk;
    return SubPage(
      title: 'Голос и перевод',
      builder: (context, insets) => ListenableBuilder(
        listenable: Listenable.merge([dub, settings, dub.packs, ?talk?.talker.options]),
        builder: (context, _) => ListView(
          padding: insets.copyWith(bottom: insets.bottom + 24),
          children: [
            SettingsSection(
              title: 'Ролики',
              note:
                  'Телефон читает перевод вслух, а оригинал звучит тише. На телевизоре тоже: оставьте AxrTube на '
                  'телефоне открытым. В Shorts голоса нет.',
              children: [
                SwitchRow(
                  title: 'Озвучивать по-русски',
                  note: _state(dub.stage),
                  value: settings.russianVoice,
                  onChanged: (isOn) => isOn && !dub.pack.isReady ? askForVoice(context, dub) : dub.turn(isOn: isOn),
                ),
              ],
            ),
            SettingsSection(
              title: 'Голос',
              note: 'Общий для роликов, переводчика и «Текста в видео».',
              children: [
                ChoiceRow(
                  title: 'Голос',
                  value: settings.voice,
                  options: Voices.titles,
                  onChanged: (voice) => settings.voice = voice,
                ),
                if (dub.crowd case final crowd? when crowd.isHere)
                  PeopleRow(
                    title: 'Различать людей',
                    note: 'У каждого свой голос: мужчинам мужские, женщинам женские',
                    crowd: crowd,
                    value: settings.manyVoices,
                    onChanged: (isOn) {
                      settings.manyVoices = isOn;
                      talk?.talker.options.knowsPeople = isOn;
                    },
                  ),
              ],
            ),
            if (talk != null) _talk(talk),
            PacksSection(dub.packs),
          ],
        ),
      ),
    );
  }

  Widget _talk(TalkDesk talk) {
    final options = talk.talker.options;
    return SettingsSection(
      title: 'Переводчик',
      note:
          'Без наушников телефон читает перевод в паузах и в это время не слушает: иначе переводил бы сам себя. '
          'Живой голос хранится только на телефоне, минута занимает около 2 МБ.',
      children: [
        SwitchRow(
          title: 'Я в наушниках',
          note: 'Читать сразу и слушать не прерываясь',
          value: options.hasHeadphones,
          onChanged: (isOn) => options.hasHeadphones = isOn,
        ),
        SwitchRow(
          title: 'Говорят тихо или далеко',
          note: 'Сильнее поднимать громкость микрофона',
          value: options.isQuiet,
          onChanged: (isOn) => options.isQuiet = isOn,
        ),
        SwitchRow(title: 'Убирать шум', value: options.withoutNoise, onChanged: (isOn) => options.withoutNoise = isOn),
        SwitchRow(
          title: 'Сохранять живой голос в истории',
          value: options.keepsSound,
          onChanged: (isOn) => options.keepsSound = isOn,
        ),
      ],
    );
  }
}
