import '../app/services.dart';
import '../feed/video.dart';
import '../tv/tv_link.dart';
import '../youtube/errors.dart';

/// Выбрать файл и смотреть. С телефона фильм сразу идёт на телевизор, если тот рядом; Mac сам большой экран,
/// и на телевизор он отправляет по кнопке AXR.
extension OpenFilm on Services {
  Future<void> showFilm(Video film) async {
    if (!isDesk && !tv.isOn && hasTv) await tv.connect(tellTv, showsOwn: true);
    await playback.watch(film);
  }

  Future<void> openFilm() async {
    try {
      final about = await cinema.choose();
      if (about != null) await films?.takeFile(about);
    } on Unavailable catch (error) {
      toasts.show(error.message);
    }
  }
}
