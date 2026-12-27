import 'package:flutter/material.dart';

import '../app/services.dart';
import '../feed/wording.dart';
import '../look/dialogs.dart';
import 'clear_library.dart';

/// Рубильник: одним разом убирает с телефона всё скачанное.
Future<void> askToClearDownloads(BuildContext context, {int streams = 0}) async {
  final services = Scope.of(context), library = services.library;
  final news = library.saved.where((sound) => sound.isFresh).fold(0, (sum, sound) => sum + sound.size);
  final onlyNews = await askBelow<bool>(
    context,
    title: 'Очистить всё скачанное?',
    note:
        'Уйдут и ролики, которые вы сохранили сами. «Смотреть позже» в YouTube не изменится. '
        'Ролик, который сейчас играет, останется.',
    choices: [
      ('Удалить всё · ${Wording.bytes(library.size + streams)}', false),
      if (news > 0) ('Только новинки подписок · ${Wording.bytes(news)}', true),
    ],
  );
  if (onlyNews == null) return;
  library.clear(onlyNews: onlyNews, except: services.playback.current?.id);
  if (!onlyNews && streams > 0) await services.streams.clear();
}

String roughCount(int count) => '$count ${Wording.plural(count, 'ролик', 'ролика', 'роликов')}';
