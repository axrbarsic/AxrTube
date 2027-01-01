import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../home/chrome.dart';
import '../look/dialogs.dart';
import '../look/look.dart';
import '../settings/rows.dart';
import '../talk/people_row.dart';
import 'dub.dart';
import 'voice_pack.dart';
import 'voices.dart';

String _megabytes(int bytes) => '${(bytes / 1000000).round()} МБ';

/// Голоса ещё нет на телефоне: спрашиваем, прежде чем тратить трафик.
void askForVoice(BuildContext context, Dub dub) => unawaited(() async {
  final isSure = await askBelow<bool>(
    context,
    title: 'Скачать русский голос? ${_megabytes(dub.size)}, один раз. Потом он работает без интернета.',
    choices: [('Скачать и включить', true)],
    cancel: 'Не сейчас',
  );
  if (!(isSure ?? false)) return;
  dub.turn(isOn: true);
  unawaited(dub.fetch());
}());

/// «Русский голос»: включение, выбор голоса и сама модель.
class DubScreen extends StatelessWidget {
  const DubScreen({super.key});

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
    final services = Scope.of(context), dub = services.dub!, settings = services.settings, pack = dub.pack;
    return SubPage(
      title: 'Русский голос',
      builder: (context, insets) => ListenableBuilder(
        listenable: Listenable.merge([dub, settings, pack, ?dub.interpreter, ?dub.ears, ?dub.stress, ?dub.crowd]),
        builder: (context, _) => ListView(
          padding: insets.copyWith(bottom: insets.bottom + 24),
          children: [
            SettingsSection(
              note:
                  'Телефон сам читает русский перевод вслух, а оригинал звучит тише. Текст берётся из субтитров, '
                  'а если их нет, телефон сам разбирает речь. Ролик на телевизоре тоже заговорит по-русски: голос готовит '
                  'телефон, поэтому оставьте AxrTube открытым. В Shorts голоса нет.',
              children: [
                SwitchRow(
                  title: 'Озвучивать по-русски',
                  note: switch ((dub.interpreter?.part, dub.ears?.part, dub.stress?.part)) {
                    (final part?, _, _) => 'Докачиваю переводчик: ${(part * 100).floor()}%',
                    (_, final part?, _) => 'Докачиваю распознавание речи: ${(part * 100).floor()}%',
                    (_, _, final part?) => 'Докачиваю ударения: ${(part * 100).floor()}%',
                    _ => _state(dub.stage),
                  },
                  value: settings.russianVoice,
                  onChanged: (isOn) => isOn && !pack.isReady ? askForVoice(context, dub) : dub.turn(isOn: isOn),
                ),
                ChoiceRow(
                  title: 'Голос',
                  value: settings.voice,
                  options: Voices.titles,
                  onChanged: (voice) => settings.voice = voice,
                ),
                if (dub.crowd case final crowd? when crowd.isHere)
                  PeopleRow(
                    title: 'Разные голоса разным людям',
                    note: 'Мужчинам мужские, женщинам женские. Выбранный голос достанется первому',
                    crowd: crowd,
                    value: settings.manyVoices,
                    onChanged: (isOn) => settings.manyVoices = isOn,
                  ),
              ],
            ),
            SettingsSection(title: 'Голос на телефоне', note: pack.problem, children: [_pack(context, dub)]),
          ],
        ),
      ),
    );
  }

  Widget _pack(BuildContext context, Dub dub) => switch (dub.pack) {
    VoicePack(:final part?) => SettingsRow(
      title: 'Скачиваю: ${(part * 100).floor()}%',
      note: 'Нажмите, чтобы остановить. Скачанное не пропадёт',
      onTap: dub.pack.stop,
      trailing: SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(value: part, color: Look.cached, strokeWidth: 3),
      ),
    ),
    VoicePack(isReady: true) => SettingsRow(
      title: 'Удалить голос',
      note: 'Вместе с переводчиком и распознаванием. Освободит около ${_megabytes(dub.pack.size)}',
      color: const Color(0xFFFF453A),
      onTap: () => unawaited(_askToDelete(context, dub)),
    ),
    _ => SettingsRow(
      title: 'Скачать голос',
      note: _megabytes(dub.size),
      icon: Icons.download,
      onTap: () => unawaited(dub.fetch()),
    ),
  };

  Future<void> _askToDelete(BuildContext context, Dub dub) async {
    final isSure = await askBelow<bool>(context, title: 'Удалить голос с телефона?', choices: [('Удалить', true)]);
    if (!(isSure ?? false)) return;
    dub.pack.delete();
    dub.interpreter?.delete();
    dub.ears?.delete();
    dub.stress?.delete();
    dub.crowd?.delete();
  }
}
