import '../core/saved_map.dart';
import '../youtube/player_info.dart';
import '../youtube/source_resolver.dart';
import 'stream_store.dart';

/// Помнит, как открывались ролики из кэша просмотра: без сети адрес спросить не у кого.
class KeptStreams {
  KeptStreams(this._store, this._notes);

  static const limit = 100;

  final StreamStore _store;
  final SavedMap _notes;

  void note(PlayableSource source, {required bool audioOnly}) {
    if (!source.canKeep) return;
    final info = source.info, key = _key(info.videoId, audioOnly: audioOnly);
    final old = _notes.keys.where((other) => other != key).toList()..sort((a, b) => _at(a).compareTo(_at(b)));
    _notes.addAll({
      for (final extra in old.take(old.length + 1 - limit < 0 ? 0 : old.length + 1 - limit)) extra: null,
      key: {
        'url': '${source.url}',
        'agent': source.agent,
        'hls': source.isHls,
        'title': info.title,
        'channel': info.channel,
        'seconds': info.duration.inSeconds,
        'at': DateTime.now().millisecondsSinceEpoch,
      },
    });
  }

  /// `null`, если ролика на телефоне нет. Вид «только звук» заменяет видео и наоборот.
  Future<PlayableSource?> restore(String videoId, {required bool audioOnly}) async {
    final note = _notes[_key(videoId, audioOnly: audioOnly)] ?? _notes[_key(videoId, audioOnly: !audioOnly)];
    if (note case {
      'url': final String url,
      'agent': final String agent,
      'hls': final bool isHls,
      'title': final String title,
      'channel': final String channel,
      'seconds': final int seconds,
    } when await _has(videoId)) {
      final info = PlayerInfo(
        videoId: videoId,
        title: title,
        channel: channel,
        duration: Duration(seconds: seconds),
        isLive: false,
        hls: null,
        formats: const [],
      );
      return PlayableSource(info: info, url: Uri.parse(url), agent: agent, isHls: isHls, isKept: true);
    }
    return null;
  }

  /// Кэш замешкался — ролик открывается без него, а не ждёт вечно.
  static const _patience = Duration(seconds: 2);

  /// То же, но только если ролик лежит целиком и в нужном виде: его можно играть, не дожидаясь YouTube.
  Future<PlayableSource?> whole(String videoId, {required bool audioOnly}) async {
    if (_notes[_key(videoId, audioOnly: audioOnly)] == null) return null;
    try {
      return await _store.isWhole(videoId, audioOnly: audioOnly).timeout(_patience)
          ? await restore(videoId, audioOnly: audioOnly)
          : null;
    } on Exception {
      return null;
    }
  }

  Future<bool> _has(String videoId) async {
    try {
      return await _store.has(videoId).timeout(_patience);
    } on Exception {
      return false;
    }
  }

  static String _key(String videoId, {required bool audioOnly}) => audioOnly ? '$videoId.sound' : videoId;

  int _at(String key) => switch (_notes[key]) {
    {'at': final int at} => at,
    _ => 0,
  };
}
