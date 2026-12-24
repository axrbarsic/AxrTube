import '../core/json.dart';
import 'video.dart';
import 'video_reader.dart';

/// Ответ YouTube с роликами → страница ленты. Реклама в неё не попадает.
abstract final class FeedReader {
  static const _skipped = {
    'adSlotRenderer', 'adRenderer', 'adBreakServiceRenderer', 'displayAdRenderer', //
    'carouselAdRenderer', 'inFeedAdLayoutRenderer', 'promotedVideoRenderer',
    'promotedSparklesVideoRenderer', 'movingThumbnailRenderer',
    // Всплывающие панели листаются отдельно от ленты.
    'engagementPanelSectionListRenderer', 'engagementPanels',
  };

  static VideoPage page(Json response) {
    // Один ролик YouTube присылает и на полке, и в ленте.
    final videos = <String, Video>{};
    String? next;
    response.walk((name, value) {
      if (_skipped.contains(name)) return true;
      if (VideoReader.readers[name] case final read?) {
        final video = read(value);
        if (video != null && !video.isMovie) videos.putIfAbsent(video.id, () => video);
        return true;
      }
      final found = switch (name) {
        'continuationItemRenderer' => value['continuationEndpoint'].first('continuationCommand')['token'].string,
        'nextContinuationData' => value['continuation'].string,
        _ => null,
      };
      next = found ?? next;
      return found != null;
    });
    return VideoPage(videos.values.toList(), next: next);
  }
}
