import '../watch/watch_page.dart';
import 'playback.dart';

/// Простые вопросы и просьбы к играющему ролику.
extension PlaybackView on Playback {
  Duration get length => state.value.duration ?? source?.info.duration ?? current?.duration ?? Duration.zero;

  Duration get left {
    final left = length - state.value.position;
    return left.isNegative ? Duration.zero : left;
  }

  /// Сеть до конца ролика больше не понадобится.
  bool get isFullyLoaded =>
      (source?.url.isScheme('file') ?? false) ||
      length > Duration.zero && state.value.buffered >= length - const Duration(milliseconds: 500);

  Future<void> pause() async {
    if (state.value.isPlaying) await player.toggle();
  }

  Chapter? get chapter => page?.chapters.where((chapter) => chapter.start <= state.value.position).lastOrNull;

  Future<void> skip(Duration step) {
    final to = state.value.position + step, end = length;
    return player.seek(to < Duration.zero ? Duration.zero : (end > Duration.zero && to > end ? end : to));
  }

  /// Пока палец на экране, ролик идёт вдвое быстрее.
  Future<void> hurry({required bool isOn}) => player.setSpeed(isOn ? 2 : speed);
}
