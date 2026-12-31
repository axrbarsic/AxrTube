import '../app/services.dart';
import '../cinema/cinema_file.dart';
import 'watch_page.dart';

/// Страница ролика. Если YouTube не дал похожих роликов, ищем их по названию.
Future<WatchPage> pageOrSearch(Services services, String id) async {
  if (isCinema(id)) return const WatchPage();
  final playback = services.playback, page = await services.watchPages.of(id);
  final title = playback.current?.title ?? '';
  if (page.related.isNotEmpty || title.isEmpty || playback.current?.id != id) return page;
  try {
    final found = await services.feeds.search(title);
    return page.withRelated([...found.videos.where((video) => video.id != id).take(20)]);
  } on Exception {
    return page;
  }
}
