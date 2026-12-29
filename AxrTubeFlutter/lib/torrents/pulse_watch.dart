import 'dart:async';

import 'package:flutter/foundation.dart';

import '../cinema/cinema.dart';
import '../player/playback.dart';
import '../player/traffic.dart';
import 'film_pulse.dart';
import 'torrents.dart';

/// Следит за пульсом играющего фильма дважды в секунду, но только пока на него кто-то смотрит.
class PulseWatch extends ChangeNotifier {
  PulseWatch(this._torrents, this._playback, this._cinema, {this._now = DateTime.now});

  static const _every = Duration(milliseconds: 500);

  /// По Bluetooth чаще незачем: там идут ещё и команды пульта.
  static const farEvery = Duration(milliseconds: 1500);
  static const _farPatience = 3;

  final Torrents _torrents;
  final Playback _playback;
  final Cinema _cinema;
  final DateTime Function() _now;

  /// Раздачу качает телевизор: спрашиваем его. `null` — он качать не умеет или не отозвался.
  Future<FilmPulse?> Function()? askFar;

  /// Возьмёт ли телевизор этот фильм из раздачи сам.
  bool Function(String id) isFarFilm = (_) => false;

  final traffic = Traffic();

  /// Когда пришёл каждый кусок: свежий на карте вспыхивает.
  final arrived = <int, DateTime>{};
  FilmPulse? pulse;
  DateTime? _waiting, _asked, _farAsked;
  String? _id;
  int _misses = 0;
  Timer? _timer;
  bool _isAsking = false, _isClosed = false, _wasFar = false;

  /// Фильм идёт из раздачи, и показывать есть что.
  bool get isOn => _address != null && _playback.state.value.receiver == null;

  /// Фильм из раздачи идёт на телевизоре, и качает его он.
  bool get isFar {
    final id = _playback.current?.id;
    return askFar != null && id != null && (_playback.state.value.receiver?.isApp ?? false) && isFarFilm(id);
  }

  /// Что мешает раздаче: нет VPN, нет Wi-Fi или сама раздача сломалась.
  String? get problem {
    final hash = _address?.$1;
    return hash == null ? null : _torrents.all.where((one) => one.id == hash).firstOrNull?.problem;
  }

  bool get isWaiting => _playback.isOpening || _playback.state.value.isLoading;

  /// Сколько уже ждём картинку.
  Duration get waited => _waiting == null ? Duration.zero : _now().difference(_waiting!);

  double get speed => traffic.speed(_now());

  /// На сколько секунд фильма хватит того, что уже лежит впереди.
  Duration get supply {
    final pulse = this.pulse, length = _playback.length;
    if (pulse == null || pulse.size == 0) return Duration.zero;
    return length * (pulse.ahead / pulse.size).clamp(0, 1).toDouble();
  }

  (String, int)? get _address {
    final id = _playback.current?.id;
    if (id == null || !_playback.isFilm || !_cinema.isStream(id)) return null;
    final [hash, index] = _cinema.addressOf(id)!.path.split('/');
    return (hash, int.parse(index));
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    if (_timer != null) return;
    _timer = Timer.periodic(_every, (_) => unawaited(beat()));
    unawaited(beat());
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners) return;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> beat() async {
    final address = _address, id = _playback.current?.id;
    final isFar = this.isFar;
    if (_id != id || _wasFar != isFar) {
      _id = id;
      _wasFar = isFar;
      pulse = null;
      _asked = null;
      arrived.clear();
    }
    _waiting = isWaiting && (isOn || isFar) ? _waiting ?? _now() : null;
    if (!isFar && address == null || _isAsking) return;
    if (isFar && _farAsked != null && _now().difference(_farAsked!) < farEvery) return _flow();
    _farAsked = isFar ? _now() : null;
    _isAsking = true;
    try {
      final fresh = isFar ? await askFar!() : await _torrents.pulse(address!.$1, address.$2);
      if (_isClosed || _id != id || _wasFar != isFar) return;
      if (fresh == null) return isFar ? _missed() : null;
      _misses = 0;
      _take(fresh);
      notifyListeners();
    } finally {
      _isAsking = false;
    }
  }

  /// Между ответами телевизора закачка продолжается с прежней скоростью: иначе график рвался бы.
  void _flow() {
    if (pulse case final last?) {
      final now = _now();
      traffic.add((last.speed * now.difference(_asked ?? now).inMilliseconds / 1000).round(), now);
      _asked = now;
    }
    notifyListeners();
  }

  /// Один потерянный ответ не беда, а давно устаревшее показывать нельзя.
  void _missed() {
    if (++_misses < _farPatience) return;
    pulse = null;
    notifyListeners();
  }

  void _take(FilmPulse fresh) {
    final now = _now(), old = pulse, asked = _asked;
    if (fresh.got case final got?) {
      // Первый ответ говорит обо всём, что пришло до нас: на графике ему не место.
      traffic.record(got, now, isCurrent: old?.got != null);
    } else if (asked != null) {
      traffic.add((fresh.speed * now.difference(asked).inMilliseconds / 1000).round(), now);
    }
    _asked = now;
    if (old != null && old.have.length == fresh.have.length) {
      for (var index = 0; index < fresh.have.length; index++) {
        if (fresh.have[index] && !old.have[index]) arrived[index] = now;
      }
      arrived.removeWhere((index, at) => now.difference(at) > const Duration(seconds: 2));
    }
    pulse = fresh;
  }

  @override
  void dispose() {
    _isClosed = true;
    _timer?.cancel();
    super.dispose();
  }
}
