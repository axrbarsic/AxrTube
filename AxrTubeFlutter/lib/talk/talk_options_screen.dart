import 'package:flutter/material.dart';

import '../app/services.dart';
import '../home/chrome.dart';
import '../settings/rows.dart';
import 'people_row.dart';

/// Настройки переводчика.
class TalkOptionsScreen extends StatelessWidget {
  const TalkOptionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final talker = Scope.of(context).talk!.talker, options = talker.options, crowd = talker.packs.crowd;
    return SubPage(
      title: 'Настройки переводчика',
      builder: (context, insets) => ListenableBuilder(
        listenable: talker,
        builder: (context, _) => ListView(
          padding: insets.copyWith(bottom: insets.bottom + 24),
          children: [
            SettingsSection(
              title: 'Чтение вслух',
              note:
                  'Без наушников телефон читает перевод в паузах и в это время не слушает: иначе переводил бы сам себя.',
              children: [
                SwitchRow(
                  title: 'Я в наушниках',
                  note: 'Читать сразу и слушать не прерываясь',
                  value: options.hasHeadphones,
                  onChanged: (isOn) => options.hasHeadphones = isOn,
                ),
              ],
            ),
            SettingsSection(
              title: 'Люди',
              note: 'До восьми человек. Телефон не узнаёт, кто это, а только отличает одного от другого.',
              children: [
                PeopleRow(
                  title: 'Различать голоса',
                  note: 'Подписывать «Голос 1», «Голос 2» и читать перевод разными голосами',
                  crowd: crowd,
                  value: options.knowsPeople,
                  onChanged: (isOn) => options.knowsPeople = isOn,
                ),
              ],
            ),
            SettingsSection(
              title: 'Микрофон',
              children: [
                SwitchRow(
                  title: 'Говорят тихо или далеко',
                  note: 'Сильнее поднимать громкость',
                  value: options.isQuiet,
                  onChanged: (isOn) => options.isQuiet = isOn,
                ),
                SwitchRow(
                  title: 'Убирать шум',
                  value: options.withoutNoise,
                  onChanged: (isOn) => options.withoutNoise = isOn,
                ),
              ],
            ),
            SettingsSection(
              title: 'История',
              note: 'Всё хранится только на этом телефоне. Минута живого голоса занимает около 2 МБ.',
              children: [
                SwitchRow(
                  title: 'Сохранять живой голос',
                  value: options.keepsSound,
                  onChanged: (isOn) => options.keepsSound = isOn,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
