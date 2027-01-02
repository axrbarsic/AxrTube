import 'dart:async';

import 'package:flutter/material.dart';

import '../app/version.dart';
import '../look/look.dart';
import '../settings/rows.dart';
import 'app_update.dart';

String _megabytes(int bytes) => '${(bytes / 1000000).ceil()} МБ';

/// Вверху вкладки «AXR»: вышла новая версия. Пока новой нет, места не занимает.
class UpdateCard extends StatelessWidget {
  const UpdateCard(this.update, {super.key});

  final AppUpdate update;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: update,
    builder: (context, _) {
      final release = update.release, look = Look.of(context);
      if (release == null) return const SizedBox.shrink();
      final isLoading = update.stage == UpdateStage.loading;
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Text(
              'Вышла версия ${release.version}',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: look.primary),
            ),
            for (final note in release.notes)
              Text('• $note', style: TextStyle(fontSize: 14, height: 1.3, color: look.secondary)),
            if (update.problem case final problem?)
              Text(problem, style: const TextStyle(fontSize: 14, color: Color(0xFFFF453A))),
            const SizedBox(height: 2),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: look.chipSelected,
                foregroundColor: look.chipSelectedText,
                disabledBackgroundColor: look.track,
                disabledForegroundColor: look.primary,
                minimumSize: const Size.fromHeight(46),
              ),
              onPressed: isLoading ? null : () => unawaited(update.update()),
              child: Text(
                isLoading ? 'Скачиваю: ${(update.part * 100).floor()}%' : 'Обновить, ${_megabytes(release.size)}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// В настройках: какая версия стоит и есть ли новее.
class UpdateRow extends StatelessWidget {
  const UpdateRow(this.update, {super.key});

  final AppUpdate update;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: update,
    builder: (context, _) {
      final release = update.release, look = Look.of(context);
      final note = switch (update.stage) {
        UpdateStage.checking => 'Проверяю…',
        UpdateStage.newest => 'Это последняя версия',
        UpdateStage.loading => 'Скачиваю ${release?.version}: ${(update.part * 100).floor()}%',
        UpdateStage.failed => update.problem ?? 'Не получилось',
        _ when release != null => 'Вышла ${release.version}, ${_megabytes(release.size)}',
        _ => 'Нажмите, чтобы проверить обновление',
      };
      return SettingsRow(
        title: 'Версия $appVersion',
        note: note,
        onTap: update.isBusy ? null : () => unawaited(release == null ? update.check(isAsked: true) : update.update()),
        trailing: Text(
          release == null ? 'Проверить' : 'Обновить',
          style: TextStyle(fontSize: 17, color: update.isBusy ? look.secondary : look.accent),
        ),
      );
    },
  );
}
