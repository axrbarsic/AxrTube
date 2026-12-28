import '../feed/wording.dart';
import '../player/traffic.dart';
import 'film_pulse.dart';

/// Пульс фильма простыми словами.
abstract final class PulseWords {
  /// Что происходит прямо сейчас. Пока ждём, видно, чего именно.
  static String now(FilmPulse? pulse, {required bool isWaiting, required double speed, required Duration supply}) {
    if (pulse == null) return 'Спрашиваю движок…';
    if (pulse.isWhole) return isWaiting ? 'Открываю с телефона' : 'Фильм целиком на телефоне';
    if (isWaiting) return _waiting(pulse, speed);
    if (pulse.peers == 0) return pulse.tries > 0 ? 'Дозваниваюсь до раздающих: ${pulse.tries}' : 'Ищу раздающих';
    if (pulse.reachesEnd) return 'Скачано до самого конца';
    if (pulse.loading.isNotEmpty || speed > 0) return 'Можно смотреть, качаю наперёд';
    return supply > Duration.zero ? 'Можно смотреть, запас есть' : 'Жду раздающего';
  }

  static String _waiting(FilmPulse pulse, double speed) {
    if (pulse.peers == 0) {
      return pulse.tries > 0 ? 'Дозваниваюсь до раздающих: ${pulse.tries}' : 'Ищу, у кого взять фильм';
    }
    if (pulse.wanted case (index: _, :final part)?) {
      if (part == 0) return speed > 0 ? 'Нужный кусок следующий в очереди' : 'Раздающий на связи, жду своей очереди';
      final whole = pulse.piece.toDouble();
      return 'Качаю нужный кусок: ${Traffic.bytes(whole * part)} из ${Traffic.bytes(whole)}';
    }
    return pulse.reading == null ? 'Раздающий на связи, готовлюсь' : 'Кусок пришёл, открываю картинку';
  }

  static String time(Duration time) => switch (time.inSeconds) {
    < 60 => '${time.inSeconds} с',
    < 3600 => '${time.inMinutes} мин',
    _ => '${time.inHours} ч ${time.inMinutes % 60} мин',
  };

  /// Коротко, под колесом ожидания.
  static String brief(FilmPulse? pulse, double speed) => [
    '${Traffic.bytes(speed)}/с',
    if (pulse != null) '${pulse.peers} ${Wording.plural(pulse.peers, 'раздающий', 'раздающих', 'раздающих')}',
  ].join(' · ');
}
