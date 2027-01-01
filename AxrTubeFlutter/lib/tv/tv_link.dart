import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import '../app/services.dart';
import '../cinema/cinema_file.dart';
import '../cinema/web_film.dart';
import '../dub/dub_link.dart';
import '../player/turn_reason.dart';
import 'air.dart';
import 'tv_air.dart';
import 'tv_mode.dart';
import 'tv_voice.dart';

export 'tv_wake.dart' show TvWake;

/// Кнопка телевизора: отправить ролик туда или забрать обратно.
extension TvLink on Services {
  /// Телевизор рядом: по Wi-Fi или по Bluetooth, если роутер не пускает устройства друг к другу.
  bool get hasTv => (neighbours?.hasTv.value ?? false) || (air?.hasTv.value ?? false) || finder?.address != null;
  Listenable get tvSigns => Listenable.merge([tv, neighbours?.hasTv, air?.hasTv, finder]);

  /// Домашняя сеть быстрее, поэтому сначала она.
  /// AxrTube на телевизоре закрыт — сначала откроем.
  Future<Object?> tellTv(Object? order) => wake.tell(order);

  Future<Object?> sendTv(Object? order) async =>
      await neighbours?.tell(order) ?? await finder?.tell(order) ?? await air?.tell(order);

  /// Bluetooth нужен и телефону, и телевизору. Телевизор слушает и под заставкой: присланный ролик её уберёт.
  void meetTv() {
    final near = air = TvAir(
      const SystemAir(),
      hash: device.sha256,
      keyOf: () => profile.key,
      isAllowed: () => isTv || !_isAway,
      onOrder: isTv ? tvHost.obey : null,
    );
    for (final hasTv in [near.hasTv, ?neighbours?.hasTv]) {
      hasTv.addListener(() {
        if (hasTv.value && !isTv) tv.isOn ? tv.wakeUp() : unawaited(rejoinTv());
      });
    }
    if (isTv) {
      playback.mayGoOn = tvHost.mayGoOn;
      tvHost.last = recent.last.toMap;
      transcripts.given = tvHost.words.of;
      final mouth = SystemDub(), voice = tvHost.voice = TvVoice(playback, mouth, isPhoneHere: () => tvHost.isPhoneHere);
      mouth.onNews = voice.hear;
      tvHost.words.onNews = transcripts.renew;
    }
    profile.addListener(near.refresh);
    near.refresh();
  }

  /// Приложение выгрузили, а телевизор всё ещё показывает его ролик: пульт возвращается сам.
  Future<void> rejoinTv() async {
    final answer = await tellTv({'do': 'look', 'hand': tv.hand});
    if (answer is Map) recent.last.hear(answer['last']);
    if (answer case {'whose': 'mine', 'video': Map<String, Object?> _, 'ended': false}) {
      // Торрент может долго ждать первых кусков: он ещё не идёт, но его уже смотрят.
      if (tv.isOn || playback.isOpening || playback.state.value.isPlaying || isCinema(playback.current?.id)) return;
      await tv.connect(tellTv, picksUp: true);
    }
  }

  static String _newHand() {
    final chance = Random.secure();
    return [for (var index = 0; index < 4; index++) chance.nextInt(1 << 32).toRadixString(16)].join();
  }

  /// Приложение свёрнуто и спит. Пока оно озвучивает для телевизора, связь работает как обычно.
  bool get _isAway => WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused && !(tvHold?.isOn ?? false);

  void watchTv() {
    void check() {
      if (!tv.isOn || !isCinema(playback.current?.id)) cinema.stopLending();
    }

    tv.addListener(check);
    playback.addListener(check);
    TvMode(tv, playback, transcripts);
    const why = TurnReason.tv;
    tv
      ..isAway = (() => _isAway)
      ..current = (() => playback.current)
      ..upcoming = () {
        final queue = playback.queue, now = queue.place;
        return now == null ? const [] : [...queue.videos.skip(now + 1)];
      }
      ..hand = (memory['hand'] ??= _newHand()) as String
      ..lendFilm = cinema.lend
      ..webTicket = cinema.webTicket
      ..onTaken = () {
        cinema.leaveLending();
        unawaited(playback.close());
        toasts.show('Телевизором теперь управляют с другого устройства');
      }
      ..onTurn = (video, next) {
        // Человек уже выбрал другой ролик, просьба о нём ещё в пути.
        if (playback.isOpening) return;
        if (next.isNotEmpty) return unawaited(playback.open(video, from: [video, ...next], why: why));
        final place = playback.queue.videos.indexWhere((other) => other.id == video.id);
        unawaited(
          playback.queue.place != null && place >= 0
              ? playback.playQueue(place, why: why)
              : playback.open(video, why: why),
        );
      };
  }

  /// С [picksUp] занятый телевизор не прерываем, а берём его пульт. Но то, что играет здесь, важнее.
  Future<void> turnTv({bool picksUp = false}) async {
    if (tv.isOn) {
      await tv.disconnect();
      if (isWebFilm(playback.current?.id)) {
        toasts.show('Дальше смотрите на странице сайта');
        return playback.close();
      }
    } else {
      if (playback.current case final film? when isCinema(film.id) && !mayLend(film.id)) {
        return toasts.show(
          'Роутер не пускает телевизор к iPhone. Чтобы отправить фильм, сначала скачайте его стрелкой в списке',
          time: const Duration(seconds: 8),
        );
      }
      final isPlaying = playback.isOpening || playback.state.value.isPlaying;
      // Адрес берём заново при каждой просьбе: телевизор мог перезапуститься.
      if (await tv.connect(tellTv, picksUp: picksUp && !isPlaying)) {
        return toasts.show(isDesk ? 'Mac теперь управляет телевизором' : 'Этот телефон теперь управляет телевизором');
      }
      if (playback.current == null) toasts.show('Выберите ролик: он откроется на телевизоре');
    }
    if (playback.current != null) await playback.retry();
  }
}
