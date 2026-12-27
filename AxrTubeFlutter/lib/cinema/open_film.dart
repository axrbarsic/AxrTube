import '../app/services.dart';
import '../tv/tv_link.dart';
import '../youtube/errors.dart';

/// Выбрать файл и смотреть: на телевизоре, если он рядом, иначе здесь.
extension OpenFilm on Services {
  Future<void> openFilm() async {
    try {
      final film = await cinema.pick();
      if (film == null) return;
      if (!tv.isOn && hasTv) await tv.connect(tellTv, showsOwn: true);
      await playback.watch(film.video);
    } on Unavailable catch (error) {
      toasts.show(error.message);
    }
  }
}
