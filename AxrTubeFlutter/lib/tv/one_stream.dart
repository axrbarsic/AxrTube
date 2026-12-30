import '../player/player.dart';
import '../player/source_finder.dart';
import '../youtube/source_resolver.dart';

/// На телевизоре ролик открывается один раз, сразу с картинкой. Боевой режим только выключает её в том же потоке:
/// новый адрес YouTube отдаёт не всегда быстро, и вместо звука была бы долгая тишина.
class OneStream {
  OneStream(this._resolve, this._state);

  final Resolve _resolve;
  final PlayerState Function() _state;
  PlayableSource? _last;

  Future<PlayableSource> resolve(
    String videoId, {
    bool audioOnly = false,
    bool lightest = false,
    Set<String> excluded = const {},
  }) async {
    final now = _state(), last = _last;
    final isFine = now.videoId == videoId && now.error == null && !now.isEnded && now.position > Duration.zero;
    if (last != null && last.info.videoId == videoId && isFine) return last.again(isBlind: audioOnly);
    final found = await _resolve(videoId, excluded: excluded);
    _last = found;
    return audioOnly ? found.again(isBlind: true, isSame: false) : found;
  }
}
