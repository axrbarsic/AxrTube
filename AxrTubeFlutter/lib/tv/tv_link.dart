import 'dart:async';

import 'package:flutter/widgets.dart';

import '../app/services.dart';
import 'air.dart';
import 'tv_air.dart';
import 'tv_host.dart';

/// Кнопка телевизора: отправить ролик туда или забрать обратно.
extension TvLink on Services {
  /// Телевизор рядом: по Wi-Fi или по Bluetooth, если роутер не пускает устройства друг к другу.
  bool get hasTv => (neighbours?.hasTv.value ?? false) || (air?.hasTv.value ?? false);
  Listenable get tvSigns => Listenable.merge([tv, neighbours?.hasTv, air?.hasTv]);

  /// Домашняя сеть быстрее, поэтому сначала она.
  Future<Object?> tellTv(Object? order) async => await neighbours?.tell(order) ?? await air?.tell(order);

  /// Bluetooth нужен и телефону, и телевизору. Телевизор слушает и под заставкой: присланный ролик её уберёт.
  void meetTv() {
    final near = air = TvAir(
      const SystemAir(),
      hash: device.sha256,
      keyOf: () => profile.key,
      isAllowed: () => isTv || !_isAway,
      onOrder: isTv ? TvHost(playback, comeForward: device.comeForward).obey : null,
    );
    near.hasTv.addListener(() {
      if (near.hasTv.value) tv.wakeUp();
    });
    profile.addListener(near.refresh);
    near.refresh();
  }

  bool get _isAway => WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused;

  void watchTv() {
    tv
      ..isAway = (() => _isAway)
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
      await tv.connect(tellTv);
      if (playback.current == null) toasts.show('Выберите ролик: он откроется на телевизоре');
    }
    if (playback.current != null) await playback.retry();
  }
}
