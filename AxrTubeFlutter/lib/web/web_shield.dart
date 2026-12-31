import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../core/json.dart';
import '../core/saved_map.dart';
import '../journal/journal.dart';

/// Блокировка рекламы в браузере приложения. Движок и набор списков те же, что у Brave: что именно качать,
/// говорит каталог самого Brave. Списки обновляются сами, в приложении и в репозитории их нет.
class WebShield extends ChangeNotifier {
  WebShield(Directory folder, this._memory, this._client, {this.prepare = _ask, this.system})
    : _folder = Directory('${folder.path}/shield');

  static const _channel = MethodChannel('axrtube/web'), _log = AppLog('Web');
  static const _isOff = 'web.adsAllowed', _open = 'web.openSites';
  static const _root = 'https://raw.githubusercontent.com/brave/adblock-resources/master';

  /// Заплатки uBlock Origin: Brave добавляет их при сборке браузера, а мы собираем сами, `Tools/shield_pack.mjs`.
  static const _patches =
      'https://raw.githubusercontent.com/axrbarsic/AxrTube/alex-personal/AxrTubeFlutter/shield/patches.json';

  /// Столько же живут списки у их авторов.
  static const _fresh = Duration(days: 4);
  static const _patience = Duration(seconds: 60), _most = 8 << 20, _atOnce = 4;

  final Directory _folder;
  final SavedMap _memory;
  final http.Client _client;

  /// Собрать движок из папки: занятие системы.
  final Future<bool> Function(String folder) prepare;
  final String? system;
  Future<void>? _work;

  /// Движок собран и стоит на страже.
  bool isReady = false;

  static Future<bool> _ask(String folder) async => await _channel.invokeMethod<bool>('shield', folder) ?? false;

  bool get isOn => _memory[_isOff] != true;
  set isOn(bool value) {
    _memory[_isOff] = value ? null : true;
    notifyListeners();
  }

  /// Сайты, где человек рекламу разрешил: часть из них без неё не работает.
  Set<String> get open => {for (final one in Json(_memory[_open]).list) ?one.string};

  bool isOpen(String site) => open.contains(site);

  void turn(String site, {required bool isOpen}) {
    final sites = isOpen ? {...open, site} : open.difference({site});
    _memory[_open] = sites.isEmpty ? null : sites.toList();
    notifyListeners();
  }

  /// Что окно браузера должно знать.
  Map<String, Object?> get about => {'on': isOn, 'open': open.toList()};

  /// Вторая просьба подряд ждёт первую.
  Future<void> wake() => _work ??= _wake().whenComplete(() => _work = null);

  Future<void> _wake() async {
    if (!isOn) return;
    try {
      if (_isStale) {
        // Со старыми списками защита лучше, чем без неё: новые придут следом.
        if (!isReady && _about.existsSync()) await _raise();
        if (await _renew()) isReady = false;
      }
      if (!isReady) await _raise();
    } on Exception catch (error) {
      _log.notice('[web] защита от рекламы: $error');
    }
  }

  Future<void> _raise() async {
    if (!_about.existsSync()) return;
    isReady = await prepare(_folder.path);
    _log.notice('[web] защита от рекламы ${isReady ? 'готова' : 'не собралась'}');
    // Списки испортились на диске: в следующий раз скачаем заново.
    if (!isReady) _about.deleteSync();
    notifyListeners();
  }

  File get _about => File('${_folder.path}/about.json');
  File get _more => File('${_folder.path}/patches.json');
  bool get _isStale =>
      !_about.existsSync() || !_more.existsSync() || DateTime.now().difference(_about.lastModifiedSync()) > _fresh;

  Future<bool> _renew() async {
    final catalog = await _take('$_root/filter_lists/list_catalog.json');
    final patches = await _take('$_root/dist/resources.json');
    final more = await _take(_patches) ?? (_more.existsSync() ? _more.readAsBytesSync() : null);
    if (catalog == null || patches == null || more == null) return false;
    final wanted = lists(jsonDecode(utf8.decode(catalog)), system ?? (Platform.isIOS ? 'IOS' : 'ANDROID'));
    final draft = Directory('${_folder.path}.new');
    if (draft.existsSync()) draft.deleteSync(recursive: true);
    draft.createSync(recursive: true);
    File('${draft.path}/resources.json').writeAsBytesSync(patches);
    File('${draft.path}/patches.json').writeAsBytesSync(more);
    var missed = 0, place = 0;
    Future<void> next() async {
      while (place < wanted.length) {
        final turn = place++, one = wanted[turn];
        final text = await _take(one.url), old = File('${_folder.path}/${one.name}');
        if (text != null && isList(text)) {
          File('${draft.path}/${one.name}').writeAsBytesSync(text);
        } else if (old.existsSync()) {
          old.copySync('${draft.path}/${one.name}');
        } else {
          missed++;
        }
      }
    }

    await Future.wait([for (var hand = 0; hand < _atOnce; hand++) next()]);
    // Половина списков хуже прежнего целого набора: попробуем в другой раз.
    if (wanted.isEmpty || missed * 5 > wanted.length) {
      draft.deleteSync(recursive: true);
      _log.notice('[web] списки рекламы не скачались: нет $missed из ${wanted.length}');
      return false;
    }
    File('${draft.path}/about.json').writeAsStringSync(jsonEncode({'lists': wanted.length - missed}));
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    draft.renameSync(_folder.path);
    _log.notice('[web] списки рекламы обновлены: ${wanted.length - missed} из ${wanted.length}');
    return true;
  }

  Future<List<int>?> _take(String url) async {
    try {
      final answer = await _client.get(Uri.parse(url)).timeout(_patience);
      return answer.statusCode == 200 && answer.bodyBytes.length < _most ? answer.bodyBytes : null;
    } on Exception {
      return null;
    }
  }

  /// Вместо списка сервер иногда присылает страницу с извинениями.
  static bool isList(List<int> text) {
    final start = utf8.decode(text.take(200).toList(), allowMalformed: true).trimLeft();
    return start.isNotEmpty && !start.startsWith('<') && !start.startsWith('{');
  }

  /// Всё, что Brave включает сразу, и списки для русских сайтов. Доверенные движок узнаёт по имени.
  static List<({String name, String url})> lists(Object? catalog, String system) {
    final found = <String, bool>{};
    for (final one in Json(catalog).list) {
      final systems = [for (final name in one['platforms'].list) name.string];
      final isHere = systems.isEmpty || systems.contains(system);
      final isRussian = one['langs'].list.any((name) => name.string == 'ru');
      if (!isHere || !one['default_enabled'].isTrue && !isRussian) continue;
      for (final source in one['sources'].list) {
        final url = source['url'].string;
        if (url == null || !url.startsWith('https://')) continue;
        found.putIfAbsent(url, () => (one['permission_mask'].integer ?? 0) & 1 == 1);
      }
    }
    return [
      for (final (place, MapEntry(key: url, value: isTrusted)) in found.entries.indexed)
        (name: '${isTrusted ? 'brave' : 'other'}-${'$place'.padLeft(2, '0')}.txt', url: url),
    ];
  }
}
