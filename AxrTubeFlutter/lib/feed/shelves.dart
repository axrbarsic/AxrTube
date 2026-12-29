import 'dart:math';

import '../core/json.dart';
import 'feed_reader.dart';
import 'video.dart';

/// Полка телевизионной страницы: ролики на одну тему и продолжение самой полки.
class Shelf {
  const Shelf(this.title, this.videos, this.next);

  final String title;
  final List<Video> videos;
  final String? next;
}

/// Со входом YouTube отдаёт страницу полками. Подряд их показывать нельзя: полка «Family Guy episodes» — это два
/// десятка роликов об одном. Лентой, как в приложении YouTube, служит только полка рекомендаций.
class Shelves {
  const Shelves(this.all, this.next);

  factory Shelves.read(Json answer) {
    final all = <Shelf>[];
    for (final shelf in answer.all('shelfRenderer')) {
      // У подборок музыки на полке нет ни названия, ни автора: пустая карточка никому не нужна.
      final page = FeedReader.page(shelf), videos = [...page.videos.where((video) => video.title.isNotEmpty)];
      if (videos.isNotEmpty) all.add(Shelf(shelf['headerRenderer'].first('title').text ?? '', videos, page.next));
    }
    final list = answer.first('sectionListRenderer'), more = answer.first('sectionListContinuation');
    return Shelves(
      all,
      (list.exists ? list : more)['continuations'].first('nextContinuationData')['continuation'].string,
    );
  }

  static const _fresh = 'Recently uploaded';

  /// Знак между двумя продолжениями: в самих кодах его не бывает.
  static const _seam = '\n';

  final List<Shelf> all;

  /// Следующие полки.
  final String? next;

  /// Начало Главной: рекомендации и недавно выложенное.
  VideoPage get home {
    final main = all.first;
    return VideoPage(
      _once([
        ...main.videos,
        for (final shelf in all.skip(1))
          if (shelf.title == _fresh) ...shelf.videos,
      ]),
      next: join(main.next, next),
    );
  }

  /// Темы вперемешку: по ролику с каждой полки, и с одной полки не больше [each].
  VideoPage mixed(int each) => VideoPage(
    _once([
      for (var row = 0; row < each; row++)
        for (final shelf in all)
          if (row < min(each, shelf.videos.length)) shelf.videos[row],
    ]),
    next: join(null, next),
  );

  static List<Video> _once(List<Video> videos) {
    final ids = <String>{};
    return [...videos.where((video) => ids.add(video.id))];
  }

  /// Сначала листается главная полка, после неё остальные.
  static String? join(String? main, String? rest) =>
      main == null && rest == null ? null : '${main ?? ''}$_seam${rest ?? ''}';

  /// `null` — обычное продолжение, без полок.
  static ({String? main, String? rest})? split(String next) {
    final at = next.indexOf(_seam);
    if (at < 0) return null;
    String? some(String text) => text.isEmpty ? null : text;
    return (main: some(next.substring(0, at)), rest: some(next.substring(at + 1)));
  }
}
