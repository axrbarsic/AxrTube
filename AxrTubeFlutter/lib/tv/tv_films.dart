import '../cinema/cinema.dart';
import '../journal/journal.dart';
import '../torrents/torrent.dart';
import '../torrents/torrents.dart';
import '../youtube/errors.dart';

/// Раздачи на самом телевизоре. Телефон говорит только, какой фильм и у кого его брать, а качает телевизор сам,
/// как и ролики YouTube: роутер, который не пускает устройства друг к другу, этому не мешает.
class TvFilms {
  TvFilms(this._torrents, this._cinema) {
    _cinema.locate = _torrents.locate;
  }

  static const _log = AppLog('TV');

  final Torrents _torrents;
  final Cinema _cinema;

  /// Перед показом: раздача открыта, и движок знает, что её смотрят.
  Future<void> ready(String id) async {
    final address = _cinema.addressOf(id);
    if (address == null || !address.isScheme(Torrents.scheme)) return;
    final [hash, index] = address.path.split('/');
    await _torrents.wake();
    final torrent = _known(hash) ?? await _open(hash);
    if (!torrent.films.any((file) => '${file.index}' == index)) throw const Unavailable('Этой серии в раздаче нет');
    await _torrents.resume(torrent);
  }

  Torrent? _known(String hash) => _torrents.all.where((one) => one.id == hash).firstOrNull;

  Future<Torrent> _open(String hash) async {
    // Места на телевизоре мало: прежние раздачи уже посмотрели.
    for (final old in [..._torrents.all]) {
      await _torrents.remove(old, withFiles: true);
    }
    _log.notice('[film] открываю раздачу на телевизоре');
    final torrent = await _torrents.add(_cinema.magnet.codeUnits);
    _log.notice('[film] раздача открыта, файлов ${torrent.files.length}');
    return torrent;
  }
}
