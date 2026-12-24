import '../feed/feed_reader.dart';
import '../feed/video.dart';
import '../youtube/client_profile.dart';
import '../youtube/errors.dart';
import '../youtube/innertube.dart';
import 'channel.dart';

/// Страницы каналов, подписка и лайки.
class Channels {
  const Channels(this._tube);

  /// Вкладка «Видео».
  static const _videos = 'EgZ2aWRlb3PyBgQKAjoA';

  final InnerTube _tube;

  Future<(Channel, VideoPage)> open(String name) async {
    final id = await _idOf(name);
    final page = await _tube.send('browse', ClientProfile.search, {'browseId': id, 'params': _videos});
    return (Channel.read(page, id), FeedReader.page(page));
  }

  Future<VideoPage> more(String after) async =>
      FeedReader.page(await _tube.send('browse', ClientProfile.search, {'continuation': after}));

  /// Телевизионная лента называет канал только именем «@…».
  Future<String> _idOf(String name) async {
    if (!name.startsWith('@')) return name;
    final answer = await _tube.send('navigation/resolve_url', ClientProfile.search, {
      'url': 'https://www.youtube.com/$name',
    });
    return answer.at(['endpoint', 'browseEndpoint', 'browseId']).string ?? (throw const Unavailable('Канал не найден'));
  }

  /// Подписку и лайк знает только телевизионный клиент: вход действует для него.
  Future<Relation> relation(String videoId) async =>
      Relation.read(await _tube.send('next', ClientProfile.tv, {'videoId': videoId}, account: await _account()));

  Future<void> subscribe(String channelId, {required bool isOn}) =>
      _act(isOn ? 'subscription/subscribe' : 'subscription/unsubscribe', {
        'channelIds': [channelId],
      });

  Future<void> like(String videoId, {required bool isOn}) => _act(isOn ? 'like/like' : 'like/removelike', {
    'target': {'videoId': videoId},
  });

  Future<void> _act(String endpoint, Map<String, Object?> body) async =>
      _tube.send(endpoint, ClientProfile.tv, body, account: await _account());

  Future<String> _account() async => await _tube.token() ?? (throw const SignInRequired('Войдите в аккаунт'));
}
