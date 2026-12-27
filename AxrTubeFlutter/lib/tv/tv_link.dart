import 'dart:async';

import '../app/services.dart';

/// Кнопка телевизора: отправить ролик туда или забрать обратно.
extension TvLink on Services {
  void watchTv() {
    tv
      ..current = (() => playback.current)
      ..upcoming = () {
        final queue = playback.queue, now = queue.place;
        return now == null ? const [] : [...queue.videos.skip(now + 1)];
      }
      ..onTurn = (video) {
        // Человек уже выбрал другой ролик, просьба о нём ещё в пути.
        if (playback.isOpening) return;
        final place = playback.queue.videos.indexWhere((other) => other.id == video.id);
        unawaited(playback.queue.place != null && place >= 0 ? playback.playQueue(place) : playback.open(video));
      };
  }

  Future<void> turnTv() async {
    if (tv.isOn) {
      await tv.disconnect();
    } else {
      // Адрес берём заново при каждой просьбе: телевизор мог перезапуститься.
      await tv.connect((order) async => await neighbours?.tell(order));
      if (playback.current == null) toasts.show('Выберите ролик: он откроется на телевизоре');
    }
    if (playback.current != null) await playback.retry();
  }
}
