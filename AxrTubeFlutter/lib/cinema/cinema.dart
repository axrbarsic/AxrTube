import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/saved_map.dart';
import '../feed/video.dart';
import '../journal/journal.dart';
import '../torrents/torrents.dart';
import '../tv/tv_ticket.dart';
import '../youtube/errors.dart';
import '../youtube/player_info.dart';
import '../youtube/source_resolver.dart';
import 'cinema_file.dart';
import 'cinema_link.dart';
import 'veil.dart';
import 'web_film.dart';

/// Фильмы с телефона: какие выбраны, откуда их играть и как отдать телевизору.
class Cinema {
  Cinema(
    this._link,
    this._shelf, {
    required this._hash,
    required this._keyOf,
    this._pause = const Duration(milliseconds: 700),
  });

  static const _log = AppLog('Cinema');
  static const _remembered = 600, _turns = 35;

  final CinemaLink _link;
  final SavedMap _shelf;
  final Future<String> Function(String text) _hash;
  final String? Function() _keyOf;
  final Duration _pause;

  Veil get _veil => switch (_keyOf()) {
    final key? => Veil(key, _hash),
    _ => throw const Unavailable('Войдите в один аккаунт на телефоне и телевизоре'),
  };

  // MARK: Телефон

  bool _isLending = false;

  /// Где сейчас лежит то, что ещё качает торрент.
  Uri Function(Uri address) locate = (address) => address;
  Future<int> sizeOf(String path) => File(path).length();

  /// Файл, который человек выбрал в системном окне; `null` — передумал.
  Future<Map<Object?, Object?>?> choose() => _link.pick();

  Future<CinemaFile?> pick() async {
    final about = await choose();
    return about == null ? null : keep(about);
  }

  /// Запоминает файл, чтобы к нему можно было вернуться.
  Future<CinemaFile> keep(Map<Object?, Object?> about) async {
    final file = await CinemaFile.of(about, _hash);
    if (_shelf.keys.length >= _remembered && _shelf[file.id] == null) _shelf[_shelf.keys.first] = null;
    _shelf[file.id] = file.toMap();
    return file;
  }

  bool knows(String id) => _shelf[id] != null;

  /// Играет из раздачи, а не из файла.
  bool isStream(String id) => addressOf(id)?.isScheme(Torrents.scheme) ?? false;

  /// Где фильм лежит: в файле, в раздаче или у телефона, который его прислал.
  Uri? addressOf(String id) => _tickets[id] ?? (knows(id) ? Uri.tryParse(fileOf(id).uri) : null);

  /// Записка для телевизора: прочесть её может только он.
  Future<Map<String, Object?>> hide(Map<String, Object?> what) => _veil.hide(what);

  Future<String> idOf(Map<Object?, Object?> about) async => (await CinemaFile.of(about, _hash)).id;

  CinemaFile fileOf(String id) =>
      CinemaFile.read(id, _shelf[id]) ?? (throw const Unavailable('Этот файл лежит на другом телефоне'));

  /// Видео с сайтов: на телефоне те, что отдали телевизору, на телевизоре то, что идёт.
  final _webs = <String, WebFilm>{};

  /// Телефон только помнит адрес: показывать будет телевизор.
  Future<Video> takeWeb(WebFind find) async {
    final film = find.film!, id = '${WebFilm.mark}${await _hash('${film.url}')}';
    if (_webs.length > 20) _webs.remove(_webs.keys.first);
    _webs[id] = film;
    return Video(id: id, title: find.title.isEmpty ? find.site : find.title, channel: find.site);
  }

  WebFilm _webOf(String id) =>
      _webs[id] ?? (throw const Unavailable('Адрес этого видео устарел. Откройте его на сайте ещё раз'));

  /// Что открыть телевизору: дорогу к сайту он найдёт сам. `null` — это не видео с сайта.
  Future<Map<String, Object?>?> webTicket(String id) async => isWebFilm(id) ? _veil.hide(_webOf(id).toMap()) : null;

  /// Перед показом на телевизоре.
  Future<void> look(String id, http.Client client) async => _webs[id]?.look(client);

  /// Маленькая сеть телевизора: имя и пароль.
  Future<({String name, String secret})> netOf(Future<Object?> Function(Map<String, Object?> order) ask) async {
    final net = await _net(_veil, ask);
    return (name: net['name']! as String, secret: net['secret']! as String);
  }

  /// Просит телевизор открыть свою сеть, входит в неё и открывает файл. В ответе — всё, что нужно телевизору.
  Future<Map<String, Object?>> lend(String id, Future<Object?> Function(Map<String, Object?> order) ask) async {
    final file = fileOf(id), veil = _veil, net = await _net(veil, ask);
    _isLending = true;
    final place = await _link.lend({...net, 'uri': file.uri, 'title': file.title});
    _log.notice('[film] телефон в сети телевизора, частота ${place['frequency']}');
    return veil.hide({'address': place['address'], 'port': place['port'], 'key': place['key']});
  }

  Future<Map<String, Object?>> _net(Veil veil, Future<Object?> Function(Map<String, Object?> order) ask) async {
    for (var turn = 0; turn < _turns; turn++) {
      final answer = await ask({'do': 'net', 'claims': true, if (turn == 0) 'fresh': true});
      if (answer is! Map) {
        throw const Unavailable('Телевизор не ответил. Проверьте, что AxrTube на нём обновлён');
      }
      if (answer['netProblem'] case final String reason) throw Unavailable('Прямая связь не открылась: $reason');
      if (await veil.open(answer['net']) case final net?) return net;
      await Future<void>.delayed(_pause);
    }
    throw const Unavailable('Телевизор не открыл прямую связь');
  }

  /// Фильм больше не нужен.
  void stopLending() {
    if (!_isLending) return;
    _isLending = false;
    unawaited(_link.unlend());
  }

  /// Пульт забрал другой телефон, а фильм по-прежнему читается отсюда: раздача кончится сама.
  void leaveLending() => _isLending = false;

  // MARK: Телевизор

  final _tickets = <String, Uri>{};

  /// Раздача, которую просит открыть телефон.
  String magnet = '';

  /// Качать её только через VPN; иначе решил телефон.
  bool needsVpn = true;
  Map<String, Object?>? net;
  String? netProblem;
  bool _isOpening = false, _hasDoor = false;

  /// Ответа не ждут: телефон спросит ещё раз. С [isFresh] прежней сети не верим: система могла её закрыть.
  Future<void> openNet({bool isFresh = false}) async {
    if (_isOpening || net != null && !isFresh) return;
    _isOpening = true;
    net = null;
    netProblem = null;
    try {
      final about = await _link.host();
      net = await _veil.hide({for (final MapEntry(:key, :value) in about.entries) '$key': value});
      _log.notice('[film] сеть телевизора открыта, частота роутера ${about['frequency']}');
    } on Unavailable catch (error) {
      netProblem = error.message;
      _log.error('[film] сеть не открылась: ${error.message}');
    } finally {
      _isOpening = false;
    }
  }

  /// Компьютер позвонит сам: говорим ему, куда. `null` — не вышло.
  Future<Map<String, Object?>?> openDoor() async {
    try {
      final about = await _link.door();
      _hasDoor = true;
      _log.notice('[film] ждём компьютер');
      return await _veil.hide({'port': about['port'], 'key': about['key']});
    } on Unavailable catch (error) {
      _log.error('[film] дверь не открылась: ${error.message}');
      return null;
    }
  }

  /// `false`, если просьба не от своего телефона.
  Future<bool> accept(String id, Object? hidden) async {
    final ticket = await _veil.open(hidden);
    if (TvTicket.read(ticket) case final film? when film.files.containsKey(id)) {
      // Сеть для прежнего фильма с телефона больше не нужна.
      closeNet();
      magnet = film.magnet;
      needsVpn = film.needsVpn;
      _tickets
        ..clear()
        ..addAll({
          for (final MapEntry(:key, :value) in film.files.entries)
            key: Uri(scheme: Torrents.scheme, path: '${film.hash}/$value'),
        });
      return true;
    }
    if (WebFilm.read(ticket) case final film? when isWebFilm(id)) {
      closeNet();
      _tickets.clear();
      _webs
        ..clear()
        ..[id] = film;
      return true;
    }
    if (ticket case {'door': final String key} when _hasDoor) {
      _tickets
        ..clear()
        ..[id] = Uri(scheme: PlayableSource.cinema, host: 'door', port: 1, path: '/$key');
      return true;
    }
    if (ticket case {'address': final String address, 'port': final int port, 'key': final String key}) {
      _tickets
        ..clear()
        ..[id] = Uri(scheme: PlayableSource.cinema, host: address, port: port, path: '/$key');
      return true;
    }
    return false;
  }

  void closeNet() {
    if (net == null && !_hasDoor) return;
    net = null;
    _hasDoor = false;
    _tickets.clear();
    unawaited(_link.unhost());
  }

  // MARK: Плеер

  /// [isBlind] — в боевом режиме нужен один звук.
  PlayableSource source(String id, {bool isBlind = false}) {
    if (isWebFilm(id)) return _webSource(id, _webOf(id), isBlind: isBlind);
    final uri = locate(_tickets[id] ?? Uri.parse(fileOf(id).uri)), file = CinemaFile.read(id, _shelf[id]);
    return PlayableSource(
      info: PlayerInfo(
        videoId: id,
        title: file?.title ?? '',
        channel: '',
        duration: file?.duration ?? Duration.zero,
        isLive: false,
        hls: null,
        formats: const [],
      ),
      url: uri,
      agent: '',
      isHls: false,
      isBlind: isBlind,
    );
  }

  PlayableSource _webSource(String id, WebFilm film, {required bool isBlind}) => PlayableSource(
    info: PlayerInfo(
      videoId: id,
      title: '',
      channel: '',
      duration: Duration.zero,
      isLive: film.isLive,
      hls: null,
      formats: const [],
    ),
    url: film.url,
    agent: film.headers['User-Agent'] ?? '',
    isHls: film.kind == WebKind.hls,
    mime: film.kind.mime,
    headers: film.headers,
    isBlind: isBlind,
  );
}
