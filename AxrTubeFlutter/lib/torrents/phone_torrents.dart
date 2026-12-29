import 'dart:async';

import 'package:flutter/services.dart';

import '../core/json.dart';
import '../journal/journal.dart';
import '../settings/settings.dart';
import '../youtube/errors.dart';
import 'torrent.dart';
import 'torrents.dart';

/// Торренты на Android: качает библиотека внутри приложения, а плеер и телевизор читают файл прямо у неё.
class PhoneTorrents extends Torrents {
  PhoneTorrents([this._settings]);

  final Settings? _settings;
  bool? _mayRoam, _needsVpn;
  static const _channel = MethodChannel('axrtube/torrents');
  static const _news = EventChannel('axrtube/torrents/news');
  static const _log = AppLog('Torrents');

  final _known = <String, Torrent>{};
  StreamSubscription<Object?>? _hearing;

  @override
  List<Torrent> get all => _known.values.toList()..sort((one, other) => other.order.compareTo(one.order));

  /// Раз в секунду, пока приложение на экране, система рассказывает обо всех раздачах.
  @override
  Future<void> start() async {
    _settings?.addListener(_tellRules);
    _tellRules();
    _hearing ??= _news.receiveBroadcastStream().listen(
      (news) => _heard(Json(news)),
      onError: (Object error) => _log.error('движок торрентов: $error'),
    );
  }

  /// Мобильный интернет и дорогу мимо VPN разрешает только человек.
  void _tellRules() {
    final may = _settings?.torrentsOnCellular ?? false, needsVpn = _settings?.torrentsNeedVpn ?? true;
    if (_mayRoam == may && _needsVpn == needsVpn) return;
    _mayRoam = may;
    _needsVpn = needsVpn;
    _ask('rules', {'roam': may, 'vpn': needsVpn}).ignore();
  }

  void _heard(Json news) {
    final seen = <String>{};
    for (final (index, one) in news.list.indexed) {
      final id = one['info_hash'].string;
      if (id == null) continue;
      seen.add(id);
      // Пока название и список файлов не пришли, показывать нечего.
      if (one['files'].list.isEmpty) continue;
      _update(_known[id] ??= Torrent.read(one, order: one['order'].integer ?? index), one);
    }
    _known.removeWhere((id, _) => !seen.contains(id));
    notifyListeners();
  }

  static void _update(Torrent torrent, Json one) => torrent
    ..done = [for (final part in one['done'].list) part.integer ?? 0]
    ..isLive = one['live'].isTrue
    ..speed = one['speed'].number ?? 0
    ..peers = one['peers'].integer ?? 0
    ..problem = one['problem'].string;

  @override
  Future<Torrent> add(List<int> what) async {
    final about = Json(await _ask('add', Uint8List.fromList(what))), torrent = Torrent.read(about);
    if (torrent.id.isEmpty) throw const Unavailable('Эту раздачу открыть не удалось');
    if (torrent.films.isEmpty) {
      await remove(torrent, withFiles: true);
      throw const Unavailable('В этой раздаче нет фильма');
    }
    final known = _known[torrent.id] ??= Torrent.read(about, order: about['order'].integer ?? 0);
    _update(known, about);
    notifyListeners();
    return known;
  }

  @override
  Future<void> choose(Torrent torrent, Set<int> files) =>
      _ask('choose', {'id': torrent.id, 'files': files.toList()..sort()});
  @override
  Future<void> resume(Torrent torrent) => _ask('resume', torrent.id);
  @override
  Future<void> pause(Torrent torrent) => _ask('pause', torrent.id);

  @override
  Future<void> remove(Torrent torrent, {required bool withFiles}) async {
    await _ask('remove', {'id': torrent.id, 'files': withFiles});
    _known.remove(torrent.id);
    notifyListeners();
  }

  /// Файл .torrent приходит адресом системы, а не путём.
  @override
  Future<List<int>> read(String place) async => await _ask('read', place) as List<int>;

  static Future<Object?> _ask(String what, Object? about) async {
    try {
      return await _channel.invokeMethod<Object?>(what, about);
    } on PlatformException catch (error) {
      throw Unavailable(error.message ?? 'Эту раздачу открыть не удалось');
    }
  }

  @override
  void dispose() {
    _settings?.removeListener(_tellRules);
    unawaited(_hearing?.cancel());
    super.dispose();
  }
}
