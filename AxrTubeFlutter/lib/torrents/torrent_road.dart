/// Почему торрентам сейчас нельзя в сеть.
enum TorrentStop {
  vpn('Жду VPN', 'VPN выключен, поэтому торренты стоят: иначе их увидел бы провайдер. Включите VPN и попробуйте снова'),
  wifi(
    'Жду Wi-Fi',
    'Торренты качаются только по Wi-Fi. Мобильный интернет разрешает переключатель в «Фильмах и торрентах»',
  );

  const TorrentStop(this.brief, this.reason);

  final String brief, reason;
}

/// Какой дорогой торренты ходят в сеть. Через VPN движок привязан к самому туннелю: пропал туннель — другой дороги нет.
class TorrentRoad {
  const TorrentRoad._(this.net, [this.stop]);

  static const any = 'any', none = 'none';

  /// Обычный интернет, без присмотра.
  static const open = TorrentRoad._(any);
  static const closed = TorrentRoad._(none, TorrentStop.vpn);

  /// Имя туннеля, [any] или [none]: без сети движок только отдаёт плееру то, что уже скачано.
  final String net;
  final TorrentStop? stop;

  /// Не удалось узнать про VPN — считаем, что его нет.
  static Future<TorrentRoad> find({
    required bool needsVpn,
    required Future<String?> Function() tunnel,
    Future<bool> Function()? mayLoad,
  }) async {
    final String net;
    if (needsVpn) {
      final String? name;
      try {
        name = await tunnel();
      } on Exception {
        return closed;
      }
      if (name == null || name.isEmpty) return closed;
      net = name;
    } else {
      net = any;
    }
    return TorrentRoad._(net, mayLoad == null || await mayLoad() ? null : TorrentStop.wifi);
  }
}
