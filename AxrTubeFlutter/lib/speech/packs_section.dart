import 'dart:async';

import 'package:flutter/material.dart';

import '../look/dialogs.dart';
import '../look/look.dart';
import '../settings/rows.dart';
import '../talk/talk_packs.dart';
import 'speech_packs.dart';

String megabytes(int bytes) => '${(bytes / 1000000).ceil()} МБ';

/// Список нейросетей: у каждой видно, зачем она, скачана ли и сколько весит.
class PacksSection extends StatelessWidget {
  const PacksSection(this.packs, {super.key});

  final SpeechPacks packs;

  static const _red = Color(0xFFFF453A);

  static (String, String) _about(SpeechPart part) => switch (part) {
    SpeechPart.voice => ('Голос', 'Читает вслух'),
    SpeechPart.stress => ('Ударения', 'Чтобы русский голос не ошибался в словах'),
    SpeechPart.interpreter => ('Перевод', 'Для роликов, разговоров и текста'),
    SpeechPart.ears => ('Распознавание речи', 'Слышит слова, когда нет субтитров, и в переводчике'),
    SpeechPart.crowd => ('Кто говорит', 'Отличает одного человека от другого'),
    SpeechPart.sight => ('Объём', 'Для «Матрицы» через камеру: что ближе, а что дальше'),
  };

  /// Языков бывает много: называем первые.
  String? _languages(SpeechPart part) {
    final names = [for (final language in packs.languagesOf(part)) TalkPacks.nameOf(language)];
    if (names.isEmpty) return null;
    final rest = names.length - 4;
    return '${names.take(4).join(', ')}${rest > 0 ? ' и ещё $rest' : ''}';
  }

  Widget _row(BuildContext context, SpeechPart part) {
    final (title, about) = _about(part);
    final look = Look.of(context), loaded = packs.partOf(part);
    final isReady = packs.isReady(part);
    final state = switch (loaded) {
      final loaded? => 'Скачиваю: ${(loaded * 100).floor()}%',
      _ when isReady => 'Скачано, ${megabytes(packs.weightOf(part))}',
      _ when packs.isFailed(part) => 'Связь прервалась. Нажмите, чтобы продолжить',
      _ when packs.isFetchingAll => 'Ждёт очереди, ${megabytes(packs.missingOf(part))}',
      _ => 'Скачать, ${megabytes(packs.missingOf(part))}',
    };
    return SettingsRow(
      title: title,
      note: [about, ?_languages(part), state].join('\n'),
      onTap: loaded != null ? null : () => unawaited(isReady ? _askToDelete(context, part, title) : packs.fetch(part)),
      trailing: loaded != null
          ? SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(value: loaded, color: Look.cached, strokeWidth: 3),
            )
          : Icon(
              isReady ? Icons.delete_outline : Icons.download,
              size: 24,
              color: isReady ? look.secondary : look.accent,
              semanticLabel: isReady ? 'Удалить' : 'Скачать',
            ),
    );
  }

  Future<void> _askToDelete(BuildContext context, SpeechPart part, String title) async {
    final isSure = await askBelow<bool>(
      context,
      title: 'Удалить «$title»? Понадобится снова — придётся скачать ещё раз.',
      choices: [('Удалить', true)],
    );
    if (isSure ?? false) packs.delete(part);
  }

  Future<void> _askToDeleteAll(BuildContext context) async {
    final isSure = await askBelow<bool>(
      context,
      title: 'Удалить все нейросети? Русский голос и переводчик без них не работают.',
      choices: [('Удалить всё', true)],
    );
    if (isSure ?? false) packs.deleteAll();
  }

  @override
  Widget build(BuildContext context) {
    final missing = packs.missing, weight = packs.weight;
    return SettingsSection(
      title: weight > 0 ? 'Нейросети на телефоне, занято ${megabytes(weight)}' : 'Нейросети на телефоне',
      note:
          'Одни и те же нейросети работают в роликах, в переводчике и в «Тексте в видео»: качаются один раз и потом '
          'обходятся без интернета. Сначала скачивается английский, другие языки докачаются сами, когда понадобятся.',
      children: [
        if (packs.isFetchingAll)
          ActionRow(title: 'Остановить закачку', icon: Icons.close, onTap: packs.stop)
        else if (missing > 0)
          ActionRow(
            title: 'Скачать всё, ${megabytes(missing)}',
            icon: Icons.download,
            onTap: () => unawaited(packs.fetchAll()),
          ),
        for (final part in packs.parts) _row(context, part),
        if (weight > 0 && !packs.isFetchingAll)
          SettingsRow(title: 'Удалить всё', color: _red, onTap: () => unawaited(_askToDeleteAll(context))),
      ],
    );
  }
}
