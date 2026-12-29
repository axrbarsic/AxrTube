import '../torrents/torrents.dart';

/// Записка телевизору: какую раздачу открыть, у кого её брать и под какими номерами телефон помнит серии.
class TvTicket {
  const TvTicket(this.hash, this.files, this.way, {this.needsVpn = true});

  static TvTicket? read(Map<String, Object?>? map) {
    if (map case {'torrent': final String hash, 'files': final Map<String, Object?> files} when _hash.hasMatch(hash)) {
      return TvTicket(
        hash,
        {
          for (final MapEntry(:key, :value) in files.entries)
            if (value is int) key: value,
        },
        (trackers: _words(map['trackers']), peers: _words(map['peers'])),
        needsVpn: map['bare'] != true,
      );
    }
    return null;
  }

  static final _hash = RegExp(r'^[0-9a-f]{40}$');

  /// По Bluetooth идёт медленно: лишнего не шлём.
  static const _trackers = 12, _peers = 30;

  static List<String> _words(Object? list) => [
    for (final one in list is List ? list : const <Object?>[])
      if (one is String) one,
  ];

  final String hash;

  /// Номер фильма у телефона и номер файла в раздаче.
  final Map<String, int> files;
  final TorrentWay way;

  /// Без VPN телевизору эту раздачу не качать.
  final bool needsVpn;

  Map<String, Object?> toMap() => {
    'torrent': hash,
    'files': files,
    'trackers': [...way.trackers.take(_trackers)],
    'peers': [...way.peers.take(_peers)],
    if (!needsVpn) 'bare': true,
  };

  /// С адресами тех, кто уже раздаёт телефону, фильм начинается сразу, без поиска.
  String get magnet => [
    'magnet:?xt=urn:btih:$hash',
    for (final one in way.trackers) 'tr=${Uri.encodeQueryComponent(one)}',
    for (final one in way.peers) 'x.pe=${Uri.encodeQueryComponent(one)}',
  ].join('&');
}
