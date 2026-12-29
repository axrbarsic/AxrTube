import '../core/json.dart';
import '../feed/feed_reader.dart';
import '../feed/video.dart';
import '../feed/wording.dart';
import '../youtube/client_profile.dart';
import '../youtube/innertube.dart';

/// Глава ролика.
class Chapter {
  const Chapter(this.title, this.start);
  final String title;
  final Duration start;
}

/// Что показано под плеером: похожие ролики, главы, канал и счётчики.
class WatchPage {
  const WatchPage({
    this.related = const [],
    this.chapters = const [],
    this.channelId,
    this.channel,
    this.picture,
    this.subscribers,
    this.likes,
    this.description,
    this.views,
    this.published,
  });

  WatchPage withRelated(List<Video> related) => WatchPage(
    related: related,
    chapters: chapters,
    channelId: channelId,
    channel: channel,
    picture: picture,
    subscribers: subscribers,
    likes: likes,
    description: description,
    views: views,
    published: published,
  );

  /// Сколько похожих роликов показываем под плеером.
  static const _limit = 25;

  final List<Video> related;
  final List<Chapter> chapters;
  final String? channelId, channel, subscribers, likes, description, published;
  final Uri? picture;
  final int? views;

  static WatchPage read(Json page, String videoId) {
    final columns = page.at(['contents', 'twoColumnWatchNextResults']), side = columns['secondaryResults'];
    final owner = page.first('videoOwnerRenderer'), like = page.first('likeButtonViewModel');
    final about = page.first('videoSecondaryInfoRenderer'), head = page.first('videoPrimaryInfoRenderer');
    final shown = head['viewCount'].first('videoViewCountRenderer')['viewCount'].text;
    final button = like.first('defaultButtonViewModel');
    return WatchPage(
      related: [
        ...FeedReader.page(
          side.exists ? side : page['contents'],
        ).videos.where((video) => video.id != videoId).take(_limit),
      ],
      chapters: _chapters(page),
      channelId: owner.at(['navigationEndpoint', 'browseEndpoint', 'browseId']).string,
      channel: owner['title'].text,
      picture: owner['thumbnail'].picture,
      subscribers: owner['subscriberCountText'].text,
      likes: (button.exists ? button : like)
          .all('buttonViewModel')
          .map((item) => item['title'].string ?? '')
          .where((title) => title.isNotEmpty)
          .firstOrNull,
      description: about['attributedDescription'].text ?? about['description'].text,
      views: shown == null ? null : Wording.number(shown),
      published: head['relativeDateText'].text ?? head['dateText'].text,
    );
  }

  static List<Chapter> _chapters(Json page) {
    final found = <Chapter>[], starts = <Duration>{};
    for (final mark in page.all('macroMarkersListItemRenderer')) {
      final seconds = mark.at(['onTap', 'watchEndpoint', 'startTimeSeconds']).number?.toInt();
      final start = seconds == null ? Wording.duration(mark['timeDescription'].text ?? '') : Duration(seconds: seconds);
      // Одни и те же главы лежат на странице в нескольких панелях.
      if (start != null && starts.add(start)) found.add(Chapter(mark['title'].text ?? '', start));
    }
    return found..sort((a, b) => a.start.compareTo(b.start));
  }

  /// «1,2 млн подписчиков» → «1,2 млн»: так YouTube пишет рядом с названием.
  String? get shortSubscribers {
    final words = subscribers?.split(RegExp(r'\s+'));
    if (words == null || words.length < 2) return subscribers;
    final last = words.last.toLowerCase();
    return last.startsWith('подписчик') || last.startsWith('subscriber')
        ? words.take(words.length - 1).join(' ')
        : subscribers;
  }
}

class WatchPages {
  WatchPages(this._tube);

  static const _patience = Duration(seconds: 6);

  final InnerTube _tube;
  (String, Future<WatchPage>)? _last;

  /// Плееру и странице ролика нужен один и тот же ответ, поэтому последний помним.
  Future<WatchPage> of(String videoId) {
    if (_last case (final id, final page) when id == videoId) return page;
    final page = _ask(videoId);
    _last = (videoId, page);
    page.then(
      (_) {},
      onError: (Object _) {
        if (_last?.$2 == page) _last = null;
      },
    );
    return page;
  }

  Future<WatchPage> _ask(String videoId) async {
    final own = _own(videoId);
    final page = WatchPage.read(await _tube.send('next', ClientProfile.search, {'videoId': videoId}), videoId);
    final related = await own;
    return related.isEmpty ? page : page.withRelated(related);
  }

  /// Похожие для этого человека. Гостю сайт предлагает одно и то же: после «Гриффинов» только «Гриффинов».
  Future<List<Video>> _own(String videoId) async {
    try {
      final account = await _tube.token();
      if (account == null) return const [];
      final answer = await _tube
          .send('next', ClientProfile.tvRussian, {'videoId': videoId}, account: account)
          .timeout(_patience);
      return [
        ...FeedReader.page(
          answer.at(['contents', 'singleColumnWatchNextResults', 'pivot']),
        ).videos.where((video) => video.id != videoId).take(WatchPage._limit),
      ];
    } on Exception {
      return const [];
    }
  }
}
