import '../cinema/cinema_file.dart';
import '../feed/video.dart';
import '../feed/watched.dart';
import '../watch/watch_page.dart';
import 'playback.dart';
import 'sponsor_skipper.dart';

export 'turn_reason.dart';

/// Простые вопросы и просьбы к играющему ролику.
extension PlaybackView on Playback {
  bool get isFilm => isCinema(current?.id);
  bool get withPicture => !isSoundOnly;
  bool get hasNext =>
      queue.next != null || (page?.related.isNotEmpty ?? false) || current != null && settings.combatMode;
  double get speed => settings.speed;

  Duration place(String videoId) => places[videoId];
  bool isFinished(String videoId) => places.isFinished(videoId);
  Watched? watched(Video video) => places.watched(video);

  Future<void> skipOffer() async {
    if (sponsors.accept() case final end?) await leap(end);
  }

  Future<void> leap(Duration to) => player.seek(SponsorSkipper.reachesEnd(to, length) ? length : to);

  /// Картинка нужна и уже пришла. Без неё на её месте обложка, а не чернота.
  bool get showsPicture => withPicture && state.value.picture != null;

  /// Просили видео, а играет звук: YouTube отказал, и выручил скачанный или недосмотренный звук.
  bool get isSoundInstead => withPicture && !isOpening && (source?.isSound ?? false);

  Duration get length => state.value.duration ?? source?.info.duration ?? current?.duration ?? Duration.zero;

  Duration get left {
    final left = length - state.value.position;
    return left.isNegative ? Duration.zero : left;
  }

  /// Играет AxrTube на телевизоре: адрес у телефона условный, а качает телевизор.
  bool get _isOnTv => state.value.receiver?.isApp ?? false;

  /// Сеть до конца ролика больше не понадобится.
  bool get isFullyLoaded =>
      !_isOnTv && (source?.url.isScheme('file') ?? false) ||
      state.value.isWhole ||
      length > Duration.zero && state.value.buffered >= length - const Duration(milliseconds: 500);

  /// Сколько ролик проиграет без сети с этого места.
  Duration get supply {
    final now = state.value;
    if (isFullyLoaded) return left;
    final kept = now.kept.where((part) => part.from <= now.position && part.to > now.position).firstOrNull;
    final end = kept != null && kept.to > now.buffered ? kept.to : now.buffered;
    return end > now.position ? end - now.position : Duration.zero;
  }

  /// Ролик играет из сети и вот-вот останется без запаса: закачкам пора уступить ему канал.
  bool get needsNetwork {
    if (current == null || problem != null || _isOnTv || isFullyLoaded || source?.info.isLive == true) return false;
    // Открывающемуся ролику сеть нужнее всего: запаса у него ещё нет совсем.
    if (isOpening || state.value.isLoading) return true;
    return state.value.isPlaying && source != null && supply < const Duration(seconds: 15);
  }

  Future<void> pause() async {
    if (isRepairing) return stopRepair();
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
