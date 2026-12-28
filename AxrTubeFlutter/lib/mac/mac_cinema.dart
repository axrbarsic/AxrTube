import '../cinema/cinema_link.dart';
import '../youtube/errors.dart';
import 'mac_link.dart';

/// Выбор файла на Mac. Сети телевизора Mac не нужны: он звонит телевизору сам, см. `MacLend`.
class MacCinema implements CinemaLink {
  const MacCinema(this._link);

  final MacLink _link;

  @override
  Future<Map<Object?, Object?>?> pick() => _link.pick();
  @override
  Future<Map<Object?, Object?>> host() => throw const Unavailable('Mac не телевизор');
  @override
  Future<Map<Object?, Object?>> door() => throw const Unavailable('Mac не телевизор');
  @override
  Future<void> unhost() async {}
  @override
  Future<Map<Object?, Object?>> lend(Map<String, Object?> what) => throw const Unavailable('Телевизор не отвечает');
  @override
  Future<void> unlend() async {}
}
