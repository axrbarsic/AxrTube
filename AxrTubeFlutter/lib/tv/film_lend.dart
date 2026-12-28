import 'dart:async';
import 'dart:io';

import '../app/services.dart';
import '../cinema/cinema_file.dart';
import '../cinema/film_bytes.dart';
import '../cinema/film_lines.dart';
import '../cinema/veil.dart';
import '../youtube/errors.dart';
import 'tv_player.dart';

/// Отдаёт фильм телевизору: Mac или iPhone звонит ему сам и держит открытые линии, по которым тот читает файл.
class FilmLend {
  FilmLend(this._services, this._reach, {required this._onTurn}) {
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

  /// Находит дорогу к телевизору; в ответе его адрес.
  final Future<String> Function(String id, TellTv ask) _reach;

  /// Телевизор читает фильм: засыпать нельзя.
  final void Function({required bool isOn}) _onTurn;
  FilmLines? _lines;
  bool _isTaken = false;

  Future<Map<String, Object?>> lend(String id, TellTv ask) async {
    final key = _services.profile.key;
    if (key == null) throw const Unavailable('Войдите в тот же аккаунт, что и на телевизоре');
    final host = await _reach(id, ask);
    final cinema = _services.cinema, link = cinema.source(id).url;
    final bytes = link.isScheme('file') ? DiskFilm(File.fromUri(link)) : TorrentFilm(link, cinema.fileOf(id).size);
    final veil = Veil(key, _services.device.sha256), answer = await ask({'do': 'door', 'claims': true});
    final door = await veil.open(answer is Map ? answer['door'] : null);
    if (door case {'port': final int port, 'key': final String secret}) {
      _isTaken = false;
      _lines?.close();
      _lines = FilmLines(host, port, secret, bytes)..start();
      _onTurn(isOn: true);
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
    _onTurn(isOn: false);
  }
}
