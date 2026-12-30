import 'package:http/http.dart' as http;

import '../app/services.dart';
import '../feed/video.dart';
import '../tv/tv_link.dart';
import '../youtube/errors.dart';

/// Выбрать файл и смотреть. С телефона фильм сразу идёт на телевизор, если тот рядом; Mac сам большой экран,
/// и на телевизор он отправляет по кнопке AXR.
extension OpenFilm on Services {
  /// Файл или раздача готовы к показу там, где их будут смотреть.
  Future<void> readyFilm(String id, http.Client client) async {
    // Пульт мог вернуться сам, а этот фильм до телевизора не дойдёт: смотрим здесь.
    if (tv.isOn && !mayLend(id)) await tv.disconnect(stops: false);
    if (!tv.isOn || !tvTakes(id)) await films?.ready(id);
    await tvFilms?.ready(id);
    if (!tv.isOn) await cinema.look(id, client);
  }

  Future<void> showFilm(Video film, [List<Video> following = const []]) async {
    // Торрент потоком смотрят на самом телефоне: на телевизор его отправляет кнопка AXR.
    final stays = isDesk || (films?.torrents.canStream ?? false) && cinema.isStream(film.id);
    if (!stays && !tv.isOn && hasTv && mayLend(film.id)) await tv.connect(tellTv, showsOwn: true);
    // За серией сама пойдёт следующая.
    await (following.isEmpty ? playback.watch(film) : playback.open(film, from: [film, ...following]));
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
