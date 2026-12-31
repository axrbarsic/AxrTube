import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../look/dialogs.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../settings/rows.dart';
import 'tale_shelf.dart';
import 'tale_studio.dart';

/// Готовые видео: нажатие показывает, остальное в меню.
class TaleFilms extends StatelessWidget {
  const TaleFilms(this._studio, {super.key});

  final TaleStudio _studio;

  Future<void> _ask(BuildContext context, File film) async {
    final toasts = Scope.of(context).toasts;
    final shelf = Platform.isIOS ? 'Фото' : 'галерею';
    final choice = await askBelow<String>(
      context,
      title: TaleShelf.title(film),
      choices: [('Поделиться', 'share'), ('Сохранить в $shelf', 'keep'), ('Удалить', 'remove')],
    );
    switch (choice) {
      case 'share':
        await _studio.share(film);
      case 'keep':
        final isKept = await _studio.keep(film);
        toasts.show(isKept ? 'Сохранено в $shelf' : 'Не сохранилось. Попробуйте «Поделиться»');
      case 'remove':
        _studio.remove(film);
    }
  }

  @override
  Widget build(BuildContext context) {
    final films = _studio.shelf.all, look = Look.of(context);
    if (films.isEmpty) return const SizedBox.shrink();
    return SettingsSection(
      title: 'Готовые видео',
      children: [
        for (final film in films)
          SettingsRow(
            title: TaleShelf.title(film),
            note: '${(film.lengthSync() / 1000000).toStringAsFixed(1).replaceAll('.', ',')} МБ',
            icon: Icons.play_circle_outline,
            onTap: () => unawaited(_studio.watch(film)),
            trailing: IconPress(
              Icons.more_horiz,
              label: 'Что сделать с видео',
              color: look.primary,
              onTap: () => unawaited(_ask(context, film)),
            ),
          ),
      ],
    );
  }
}
