import '../feed/feed_reader.dart';
import '../feed/video.dart';
import '../journal/journal.dart';
import '../youtube/client_profile.dart';
import '../youtube/errors.dart';
import '../youtube/innertube.dart';
import 'channel.dart';

/// Страницы каналов, подписка и лайки.
class Channels {
  const Channels(this._tube);

  /// Вкладка «Видео».
  static const _videos = 'EgZ2aWRlb3PyBgQKAjoA';

  static const _shorts = 'EgZzaG9ydHPyBgUKA5oBAA==';

  /// Вкладка «О канале».
  static const _about = 'EgVhYm91dA==';

  final InnerTube _tube;

  Future<(Channel, VideoPage)> open(String name) async {
    final id = await _idOf(name);
    final page = await _tube.send('browse', ClientProfile.search, {'browseId': id, 'params': _videos});
    return (Channel.read(page, id), FeedReader.page(page));
  }

  /// Подписки аккаунта: боковое меню телевизора, а если YouTube отдал его пустым — авторы из ленты подписок.
  Future<List<Channel>> followed() async {
    final account = await _account();
    final guide = Channel.guide(await _tube.send('guide', ClientProfile.tv, const {}, account: account));
    if (guide.isNotEmpty) return guide;
    final feed = await _tube.send('browse', ClientProfile.tv, {'browseId': 'FEsubscriptions'}, account: account);
    final authors = Channel.authors(feed);
    const AppLog('Channels').notice('меню подписок пустое, каналов из ленты: ${authors.length}');
    return authors;
  }

  /// Только картинка: ответ в сотню раз легче целой страницы.
  Future<Uri?> picture(String name) async {
    final page = await _tube.send('browse', ClientProfile.search, {
      'browseId': await _idOf(name),
      'params': _about,
    }, fields: 'metadata/channelMetadataRenderer/avatar');
    final found = page.at(['metadata', 'channelMetadataRenderer', 'avatar']).picture;
    return found == null ? null : Channel.small(found);
  }

  Future<VideoPage> more(String after) async =>
      FeedReader.page(await _tube.send('browse', ClientProfile.search, {'continuation': after}));

  /// Телевизионная лента называет канал только именем «@…».
  Future<String> _idOf(String name) async {
    if (!name.startsWith('@')) return name;
    final answer = await _tube.send('navigation/resolve_url', ClientProfile.search, {
      'url': 'https://www.youtube.com/$name',
    }, fields: 'endpoint/browseEndpoint/browseId');
    final id = answer.at(['endpoint', 'browseEndpoint', 'browseId']).string ?? '';
    return id.isNotEmpty ? id : await _findId(name) ?? (throw const Unavailable('Канал не найден'));
  }

  /// YouTube не узнал имя: ищем среди каналов тот, чей адрес совпал с ним точно.
  Future<String?> _findId(String name) async {
    const onlyChannels = 'EgIQAg==';
    final found = await _tube.send('search', ClientProfile.search, {
      'query': name.substring(1),
      'params': onlyChannels,
    });
    for (final card in found.all('channelRenderer')) {
      final link = card.at(['longBylineText', 'runs']).list.firstOrNull;
      final address = link?.at(['navigationEndpoint', 'browseEndpoint', 'canonicalBaseUrl']).string;
      if (address?.toLowerCase() == '/${name.toLowerCase()}') return card['channelId'].string;
    }
    return null;
  }

  /// Подписку и лайк знает только телевизионный клиент: вход действует для него.
  /// `null` — в ответе оценки не было, и утверждать нечего.
  Future<Rating?> rating(String videoId) async =>
      Rating.read(await _tube.send('next', ClientProfile.tv, {'videoId': videoId}, account: await _account()), videoId);

  /// Подписан ли человек на автора ролика. Из всего ответа нужны два слова, это меньше килобайта.
  Future<({String channelId, bool isOn})?> subscription(String videoId) async {
    const button = 'subscribeButtonRenderer(subscribed,channelId)';
    final page = await _tube.send(
      'next',
      ClientProfile.tv,
      {'videoId': videoId},
      account: await _account(),
      fields:
          'transportControls.transportControlsRenderer.buttons.button.$button,'
          'contents.singleColumnWatchNextResults.results.results.contents.itemSectionRenderer.contents'
          '.videoMetadataRenderer.owner.videoOwnerRenderer.subscribeButton.$button',
    );
    for (final found in page.all('subscribeButtonRenderer')) {
      final id = found['channelId'].string, isOn = found['subscribed'].raw;
      if (id != null && isOn is bool) return (channelId: id, isOn: isOn);
    }
    return null;
  }

  Future<void> subscribe(String channelId, {required bool isOn}) =>
      _act(isOn ? 'subscription/subscribe' : 'subscription/unsubscribe', {
        'channelIds': [channelId],
      });

  Future<void> rate(String videoId, Rating rating) => _act(
    switch (rating) {
      Rating.like => 'like/like',
      Rating.dislike => 'like/dislike',
      Rating.none => 'like/removelike',
    },
    {
      'target': {'videoId': videoId},
    },
  );

  /// Каналы, найденные поиском: их показываем над роликами.
  Future<List<Channel>> search(String query) async =>
      Channel.found(await _tube.send('search', ClientProfile.search, {'query': query})).take(3).toList();

  /// Вкладка Shorts канала.
  Future<VideoPage> shorts(String name) async {
    final body = {'browseId': await _idOf(name), 'params': _shorts};
    final page = FeedReader.page(await _tube.send('browse', ClientProfile.search, body));
    return VideoPage([for (final video in page.videos) video.asShort], next: page.next);
  }

  Future<void> _act(String endpoint, Map<String, Object?> body) async =>
      _tube.send(endpoint, ClientProfile.tv, body, account: await _account());

  Future<String> _account() async => await _tube.token() ?? (throw const SignInRequired('Войдите в аккаунт'));
}
