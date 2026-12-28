import 'torrent.dart';

/// Когда движку на телефоне пора закрыться. Без дела он только тратит батарею, а если телефон при нём уснёт,
/// останется с мёртвыми соединениями.
class EngineRest {
  EngineRest(this._isOpen);

  /// Фильм из раздачи открыт, пусть даже на паузе.
  final bool Function() _isOpen;

  static const _patience = Duration(minutes: 3);

  /// Не докачаны: ждут только Wi-Fi.
  final _unfinished = <String>{};
  DateTime? _needed;

  /// Закрыт до первой надобности. Список раздач при этом остаётся на экране.
  bool isOn = false;

  bool get isAwaited => _unfinished.isNotEmpty;

  void needed(DateTime now) {
    isOn = false;
    _needed = now;
  }

  void see(String torrent, {required bool isDone}) => isDone ? _unfinished.remove(torrent) : _unfinished.add(torrent);

  void forget(String torrent) => _unfinished.remove(torrent);

  bool isDue(Iterable<Torrent> all, DateTime now) =>
      !_isOpen() && !all.any((torrent) => torrent.isLive) && (_needed == null || now.difference(_needed!) > _patience);
}
