import 'dart:async';
import 'dart:io';

import '../app/services.dart';
import '../cinema/cinema_file.dart';
import '../cinema/veil.dart';
import '../tv/tv_player.dart';
import '../youtube/errors.dart';
import 'film_bytes.dart';
import 'film_lines.dart';

/// Отдаёт фильм телевизору: Mac звонит ему сам и держит открытые линии, по которым тот читает файл.
class MacLend {
  MacLend(this._services) {
    final tv = _services.tv, taken = tv.onTaken;
    tv
      ..lendFilm = lend
      ..onTaken = () {
        // Пульт у телефона, а фильм по-прежнему читается отсюда.
        _isTaken = true;
        taken?.call();
      }
      ..addListener(_check);
    _services.playback.addListener(_check);
  }

  final Services _services;
  FilmLines? _lines;
  bool _isTaken = false;

  Future<Map<String, Object?>> lend(String id, TellTv ask) async {
    final key = _services.profile.key, at = _services.finder?.address;
    if (key == null) throw const Unavailable('Войдите в тот же аккаунт, что и на телевизоре');
    if (at == null) throw const Unavailable('Телевизор не отвечает. Откройте на нём AxrTube');
    final cinema = _services.cinema, link = cinema.source(id).url;
    final bytes = link.isScheme('file') ? DiskFilm(File.fromUri(link)) : TorrentFilm(link, cinema.fileOf(id).size);
    final veil = Veil(key, _services.device.sha256), answer = await ask({'do': 'door', 'claims': true});
    final door = await veil.open(answer is Map ? answer['door'] : null);
    if (door case {'port': final int port, 'key': final String secret}) {
      _isTaken = false;
      _lines?.close();
      _lines = FilmLines(at.host, port, secret, bytes)..start();
      // Пока телевизор читает фильм, Mac не засыпает.
      unawaited(_services.device.keepAlive(isNeeded: true));
      return veil.hide({'door': secret});
    }
    throw const Unavailable('Обновите AxrTube на телевизоре');
  }

  void _check() {
    if (_lines == null || _isTaken) return;
    final playback = _services.playback;
    // Пока ищется адрес, прежний ролик ещё может быть на экране.
    if (playback.isOpening || _services.tv.isOn && isCinema(playback.current?.id)) return;
    _lines?.close();
    _lines = null;
    unawaited(_services.device.keepAlive(isNeeded: false));
  }
}
