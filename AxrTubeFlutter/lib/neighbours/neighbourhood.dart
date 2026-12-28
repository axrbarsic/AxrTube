import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../downloads/helpers.dart';
import '../downloads/saved_sound.dart';
import '../downloads/silence.dart';
import '../downloads/sound_download.dart';
import '../downloads/sound_library.dart';
import '../journal/journal.dart';
import 'beacon.dart';
import 'borrower.dart';
import 'lender.dart';
import 'neighbour.dart';
import 'seal.dart';

/// Телефоны одного человека в одной домашней сети. Для YouTube они один адрес, поэтому делят темп запросов,
/// вместе молчат после отказа и отдают друг другу готовое.
class Neighbourhood implements Helpers {
  Neighbourhood({
    required this._library,
    required this._beacon,
    required this._client,
    required this._folder,
    required this._freeSpace,
    required this._hash,
    required this._keyOf,
    required this._isAllowed,
    required this._isOnScreen,
    required this._system,
    this._onOrder,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _library
      ..helpers = this
      ..addListener(_libraryChanged);
  }

  /// Как часто спрашиваем друг друга и сколько верим последнему ответу.
  static const _every = Duration(seconds: 15), _trust = Duration(seconds: 40);

  /// Не отдал ролик: столько его у соседа не просим.
  static const _doubt = Duration(minutes: 10);

  /// Кто столько раз подряд не отозвался, того спрашиваем редко.
  static const _silentAfter = 3, _rarely = 8;

  static const _log = AppLog('Neighbours');

  /// Так представляется приложение на телевизоре.
  static const tvSystem = 'TV';

  final SoundLibrary _library;
  final Beacon _beacon;
  final http.Client _client;
  final Directory _folder;
  final Future<int> Function() _freeSpace;
  final Future<String> Function(String text) _hash;

  /// Общий для телефонов ключ; `null` — в аккаунт не вошли, делиться не с кем.
  final String? Function() _keyOf;

  /// Включено в настройках, и телефон в безлимитной сети.
  final Future<bool> Function() _isAllowed;
  final bool Function() _isOnScreen;
  final String _system;
  final Future<Object?> Function(Object? order)? _onOrder;

  /// Рядом открыт AxrTube на телевизоре.
  final hasTv = ValueNotifier(false);
  final DateTime Function() _now;

  final _id = List.generate(4, (_) => Random.secure().nextInt(1 << 32).toRadixString(36)).join();
  final _misses = <Address, int>{};
  final _seen = <String, Neighbour>{};

  /// Сосед мог уснуть, а запрет, о котором он сказал, ещё действует: адрес в сети у нас один.
  final _silences = <String, Silence>{};
  final _doubts = <String, DateTime>{};
  Lender? _lender;
  Borrower? _borrower;
  StreamSubscription<Address>? _calls;
  Timer? _timer;
  String? _key;
  int _port = 0, _turn = 0;
  DateTime _tickedAt = DateTime(0);
  bool _isBusy = false, _isAgain = false;
  Map<String, Object?> _told = const {};

  Iterable<Neighbour> get _near => _seen.values.where((one) => _now().difference(one.seenAt) < _trust);

  @override
  Iterable<Silence> get silences => _silences.values;

  @override
  int get sharers => 1 + _near.where((one) => one.greeting.wanted.isNotEmpty).length;

  @override
  String? get names => _near.isEmpty ? null : _near.map((one) => one.greeting.system).join(', ');

  Neighbour? get _tv => _near.where((one) => one.greeting.system == tvSystem).lastOrNull;

  /// Где он в домашней сети; `null` — роутер нас друг к другу не пускает.
  Address? get tvAddress => _tv?.address;

  void _countTvs() => hasTv.value = _tv != null;

  /// Просьба телевизору; `null` — не отозвался.
  Future<Object?> tell(Object? order) async {
    final tv = _tv, borrower = _borrower;
    return tv == null || borrower == null ? null : await borrower.tell(tv.address, order);
  }

  Neighbour? _holder(String videoId, {required bool withFilm}) => _near
      .where(
        (one) =>
            (withFilm ? one.greeting.films : one.greeting.sounds).contains(videoId) &&
            !(_doubts['${one.greeting.id} $videoId']?.isAfter(_now()) ?? false),
      )
      .firstOrNull;

  @override
  bool has(String videoId, {required bool withFilm}) => _holder(videoId, withFilm: withFilm) != null;

  /// Оба телефона считают одинаково, поэтому договариваться им не нужно.
  @override
  bool takes(String videoId) {
    final all = [
      _id,
      for (final one in _near)
        if (one.greeting.wanted.contains(videoId)) one.greeting.id,
    ]..sort();
    return all[videoId.codeUnits.fold(0, (sum, unit) => sum + unit) % all.length] != _id;
  }

  @override
  Future<SavedSound?> borrow(DownloadOrder order) async {
    final id = order.video.id, from = _holder(id, withFilm: order.pictureSide != null), borrower = _borrower;
    if (from == null || borrower == null) return null;
    try {
      final sound = await borrower.take(from.address, order);
      if (sound != null) _log.notice('$id: взят у соседа (${from.greeting.system}), YouTube не спрашивали');
      return sound;
    } on NoSpace {
      rethrow;
    } on Exception catch (error) {
      _doubts['${from.greeting.id} $id'] = _now().add(_doubt);
      _log.notice('$id: сосед не отдал, $error');
      return null;
    }
  }

  /// Пора проверить, всё ли по-прежнему: сменились сеть, аккаунт или настройка, приложение вернулось на экран.
  Future<void> refresh() async {
    if (_isBusy) {
      _isAgain = true;
      return;
    }
    _isBusy = true;
    try {
      final isNeeded = (_isOnScreen() || _library.isMoving) && await _isAllowed(), key = isNeeded ? _keyOf() : null;
      // Часы стояли: телефон спал, и прежние соединения умерли.
      final hasSlept = _now().difference(_tickedAt) > _every * 2;
      if (key != _key || hasSlept) await _close();
      if (key != null && _lender == null) await _open(key);
    } on Exception catch (error) {
      _log.notice('Соседство не началось: $error');
      await _close();
    } finally {
      _isBusy = false;
    }
    if (!_isAgain) return;
    _isAgain = false;
    await refresh();
  }

  Future<void> _open(String key) async {
    final seal = Seal(key, _hash, now: _now);
    final lender = Lender(seal, about: _about, soundOf: (id) => _library[id], onVisit: _visited, onOrder: _onOrder);
    _port = await lender.open();
    _lender = lender;
    _key = key;
    _borrower = Borrower(_client, seal, _folder, _freeSpace);
    _calls = _beacon.shine(_port).listen((address) {
      // Мог и перезапуститься: спрашиваем сразу, что бы ни было раньше.
      _misses[address] = 0;
      unawaited(_ask(address));
    }, onError: (Object error) => _log.notice('Соседей не слышно: $error'));
    _tickedAt = _now();
    _timer = Timer.periodic(_every, (_) => unawaited(_tick()));
  }

  Future<void> _close() async {
    final calls = _calls, lender = _lender;
    _calls = null;
    _lender = null;
    _borrower = null;
    _key = null;
    _timer?.cancel();
    _misses.clear();
    _seen.clear();
    _countTvs();
    await calls?.cancel();
    await lender?.close();
  }

  Future<void> dispose() {
    _library.removeListener(_libraryChanged);
    return _close();
  }

  Map<String, Object?> _about() => Greeting(
    id: _id,
    system: _system,
    port: _port,
    silence: _library.silence,
    sounds: {for (final sound in _library.saved) sound.video.id},
    films: {
      for (final sound in _library.saved)
        if (sound.film != null) sound.video.id,
    },
    wanted: _library.wanted.toSet(),
  ).toMap();

  Future<void> _tick() async {
    await refresh();
    _tickedAt = _now();
    _turn++;
    await Future.wait([
      for (final MapEntry(key: address, value: misses) in [..._misses.entries])
        if (misses < _silentAfter || _turn % _rarely == 0) _ask(address),
    ]);
    final gone = [
      for (final MapEntry(:key, :value) in _seen.entries)
        if (_now().difference(value.seenAt) >= _trust) key,
    ];
    _countTvs();
    if (gone.isEmpty) return;
    for (final id in gone) {
      _log.notice('Сосед пропал: ${_seen.remove(id)?.greeting.system}');
    }
    _library.heardNeighbour();
  }

  void _visited(Address from, {required bool hasNews}) {
    final isNew = !_misses.containsKey(from);
    _misses[from] = 0;
    if (isNew || hasNews) unawaited(_ask(from));
  }

  Future<void> _ask(Address address, {bool hasNews = false}) async {
    final borrower = _borrower;
    if (borrower == null) return;
    final path = '/${hasNews ? Lender.news : Lender.hello}/$_port';
    final greeting = Greeting.read(await borrower.ask(address, path));
    if (borrower != _borrower) return;
    if (greeting == null) {
      _misses.update(address, (count) => count + 1, ifAbsent: () => 1);
      return;
    }
    // Это наше собственное объявление.
    if (greeting.id == _id) {
      _misses.remove(address);
      return;
    }
    _misses[address] = 0;
    final before = _seen[greeting.id];
    _silences[greeting.id] = greeting.silence;
    _seen[greeting.id] = Neighbour(address, greeting, _now());
    _countTvs();
    if (before == null) _log.notice('Рядом сосед: ${greeting.system}, готовых роликов ${greeting.sounds.length}');
    if (before == null || jsonEncode(before.greeting.toMap()) != jsonEncode(greeting.toMap())) {
      _library.heardNeighbour();
    }
  }

  /// О запрете и его конце сосед узнаёт сразу, об остальном сам спросит.
  void _libraryChanged() {
    if (_lender == null) {
      if (_library.isMoving && !_isBusy) unawaited(refresh());
      return;
    }
    final silence = _library.silence.toMap();
    if ('$silence' == '$_told') return;
    _told = silence;
    for (final one in [..._near]) {
      unawaited(_ask(one.address, hasNews: true));
    }
  }
}
