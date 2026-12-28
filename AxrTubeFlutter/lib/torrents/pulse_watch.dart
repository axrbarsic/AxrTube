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

  final Torrents _torrents;
  final Playback _playback;
  final Cinema _cinema;
  final DateTime Function() _now;

  final traffic = Traffic();

  /// Когда пришёл каждый кусок: свежий на карте вспыхивает.
  final arrived = <int, DateTime>{};
  FilmPulse? pulse;
  DateTime? _waiting, _asked;
  String? _id;
  Timer? _timer;
  bool _isAsking = false, _isClosed = false;

  /// Фильм идёт из раздачи, и показывать есть что.
  bool get isOn => _address != null && _playback.state.value.receiver == null;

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
    final [hash, index] = Uri.parse(_cinema.fileOf(id).uri).path.split('/');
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
    if (_id != id) {
      _id = id;
      pulse = null;
      _asked = null;
      arrived.clear();
    }
    _waiting = isWaiting && isOn ? _waiting ?? _now() : null;
    if (address == null || _isAsking) return;
    _isAsking = true;
    try {
      final fresh = await _torrents.pulse(address.$1, address.$2);
      if (_isClosed || _id != id || fresh == null) return;
      _take(fresh);
      notifyListeners();
    } finally {
      _isAsking = false;
    }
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
