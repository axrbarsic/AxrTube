import 'sound_library.dart';

extension ClearLibrary on SoundLibrary {
  /// Играющий ролик остаётся: иначе звук оборвался бы на полуслове.
  void clear({bool onlyNews = false, String? except}) {
    for (final id in {for (final sound in saved) sound.video.id, for (final video in waiting) video.id}) {
      if (id == except || onlyNews && !isNews(id)) continue;
      cancel(id);
      remove(id);
    }
  }
}
