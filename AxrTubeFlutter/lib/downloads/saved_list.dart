import '../feed/video.dart';
import '../feed/wording.dart';
import 'sound_library.dart';

/// Строка «Сохранённого»: ролик с телефона или из «Смотреть позже».
class SavedItem {
  const SavedItem(this.video, {this.part, this.size = 0, this.isWatched = false, this.hasFilm = false});

  final Video video;

  /// Доля скачанного; `null` — на телефоне ролика нет.
  final double? part;
  final int size;
  final bool isWatched;

  /// Сохранено или качается вместе с картинкой.
  final bool hasFilm;

  /// Тот же ролик, но скачано уже больше.
  SavedItem at(double? part) =>
      part == this.part ? this : SavedItem(video, part: part, size: size, isWatched: isWatched, hasFilm: hasFilm);

  String get status => switch (part) {
    null => 'Смотреть позже · не скачано',
    1 => [hasFilm ? 'Видео' : 'Аудио', if (size > 0) Wording.bytes(size), if (isWatched) 'просмотрено'].join(' · '),
    final part => part >= 0.01 ? 'В очереди · сохранено ${(part * 100).floor()}%' : 'В очереди',
  };

  /// Недокачанные сверху, затем скачанные от новых к старым, ниже «Смотреть позже» в порядке YouTube.
  static List<SavedItem> all(SoundLibrary library, List<Video> watchLater, bool Function(String id) isWatched) {
    final waiting = library.waiting, saved = library.saved;
    final here = {for (final video in waiting) video.id, for (final sound in saved) sound.video.id};
    return [
      for (final video in waiting)
        SavedItem(video, part: library.progress(video.id) ?? 0, hasFilm: library.hasFilm(video.id)),
      for (final sound in saved)
        SavedItem(
          sound.video,
          part: 1,
          size: sound.size,
          isWatched: isWatched(sound.video.id),
          hasFilm: sound.film != null,
        ),
      for (final video in watchLater)
        if (!here.contains(video.id)) SavedItem(video, isWatched: isWatched(video.id)),
    ];
  }
}

enum SavedFilter {
  all('Все'),
  unwatched('Не просмотрено'),
  downloaded('Скачано'),
  sound('Только звук');

  const SavedFilter(this.title);
  final String title;

  bool includes(SavedItem item) => switch (this) {
    all => true,
    unwatched => !item.isWatched,
    downloaded => item.part == 1,
    sound => item.part != null && !item.hasFilm,
  };
}
