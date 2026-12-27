import '../journal/journal.dart';
import '../player/playback.dart';
import 'facts.dart';
import 'promise.dart';

/// Раз в секунду, пока ролик должен играть, сверяет обещанное с тем, что есть. На паузе ничего не делает.
class PlaybackSense {
  PlaybackSense(this._playback) {
    _playback.addListener(_changed);
  }

  static const _log = AppLog('Promise');

  final Playback _playback;
  final _sound = Promise('звук не идёт, хотя должен', const Duration(seconds: 4));
  final _opening = Promise('ролик не открывается', const Duration(seconds: 10));
  final _picture = Promise('звук идёт, а картинки нет', const Duration(seconds: 8));
  final _other = Promise('плеер играет не тот ролик, что на экране', const Duration(seconds: 5));
  late final _all = [_sound, _opening, _picture, _other];
  void Function({required bool isFine})? _start;
  String? _video, _toldProblem;
  Duration? _position;
  DateTime? _checked;
  bool _wasOpening = false;

  /// Для проверок: что нарушено.
  void Function(String name)? onBroken;

  bool get isNeeded => _playback.isOpening || _playback.state.value.isPlaying || _playback.state.value.isLoading;

  void _changed() {
    final isOpening = _playback.isOpening, problem = _playback.problem;
    if (isOpening && !_wasOpening) _start = Facts.shared?.begin('пуск');
    _wasOpening = isOpening;
    if (problem == null) return _toldProblem = null;
    _start?.call(isFine: false);
    _start = null;
    if (problem == _toldProblem) return;
    _toldProblem = problem;
    if (!RegExp('[а-яё]', caseSensitive: false).hasMatch(problem)) {
      _break('причина отказа показана не по-русски', problem);
    }
  }

  /// [isOnScreen]: в свёрнутом приложении картинки и не должно быть.
  void check(DateTime now, {bool isOnScreen = true}) {
    final playback = _playback, state = playback.state.value, id = playback.current?.id;
    // Другой ролик — другие обещания. А если прошло намного больше секунды, приложение спало.
    if (id != _video || _checked != null && now.difference(_checked!).inSeconds > 3) reset();
    _video = id;
    _checked = now;
    final isMoving = _position != null && state.position != _position;
    _position = state.position;
    if (isMoving && state.isPlaying && !playback.isOpening && state.videoId == id) {
      _start?.call(isFine: true);
      _start = null;
    }
    final isPlaying = state.isPlaying && !playback.isOpening && !state.isEnded && playback.problem == null;
    _settle(_sound, now, isKept: !isPlaying || isMoving);
    _settle(_opening, now, isKept: playback.problem != null || !playback.isOpening && !state.isLoading);
    final needsPicture =
        isOnScreen && state.receiver == null && playback.withPicture && playback.source?.isSound == false;
    _settle(
      _picture,
      now,
      isKept: !isPlaying || !isMoving || !needsPicture || state.picture != null && state.isShown != false,
    );
    _settle(_other, now, isKept: !isPlaying || state.videoId == null || state.videoId == id);
  }

  void reset() {
    for (final promise in _all) {
      promise.reset();
    }
    _position = null;
    _checked = null;
  }

  void _settle(Promise promise, DateTime now, {required bool isKept}) {
    switch (promise.check(now, isKept: isKept)) {
      case Broken():
        _break(promise.name, _scene);
      case Restored(:final after):
        _log.notice('[promise] прошло через ${after.inSeconds} с: ${promise.name}');
      case null:
    }
  }

  void _break(String name, String details) {
    _log.error('[promise] $name | $details');
    onBroken?.call(name);
  }

  /// Всё, что было в этот миг: по одной строке должно быть понятно, где искать.
  String get _scene {
    final playback = _playback, state = playback.state.value;
    return [
      'ролик ${playback.current?.id ?? '—'}, у плеера ${state.videoId ?? '—'}',
      '${state.position.inSeconds} из ${state.duration?.inSeconds ?? '?'} с',
      playback.source?.kind ?? 'нет источника',
      if (playback.isOpening)
        'открывается'
      else
        state.isLoading
            ? 'грузится'
            : state.isPlaying
            ? 'играет'
            : 'стоит',
      'запас ${playback.supply.inSeconds} с',
      if (playback.isFullyLoaded) 'скачан целиком',
      playback.settings.combatMode ? 'боевой режим' : 'обычный режим',
      if (playback.withPicture)
        'с картинкой${state.picture == null
            ? ', но её нет'
            : state.isShown == false
            ? ', но кадр до экрана не дошёл'
            : ''}',
    ].join(', ');
  }

  void dispose() => _playback.removeListener(_changed);
}
