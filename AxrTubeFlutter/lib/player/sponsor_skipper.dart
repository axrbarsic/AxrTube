import 'dart:async';

import 'package:flutter/foundation.dart';

import '../cinema/cinema_file.dart';
import '../feed/video.dart';
import '../settings/settings.dart';
import 'sponsors.dart';

typedef FindSponsors = Future<List<Sponsor>> Function(String videoId, Set<SponsorKind> kinds);

/// Пропускает вставки внутри роликов или предлагает их пропустить.
class SponsorSkipper extends ChangeNotifier {
  SponsorSkipper(this._settings, this._find);

  /// Вставка у самого конца: за ней уже нечего смотреть.
  static const _tail = Duration(seconds: 2), _edge = Duration(milliseconds: 500);

  final Settings _settings;
  final FindSponsors _find;
  int _round = 0;

  /// Отрезки для полосы ролика.
  List<Sponsor> parts = const [];

  /// Отрезок, для которого показана кнопка «Пропустить».
  Sponsor? offer;

  /// Вернуться во вставку вручную можно: второй раз она не пропускается.
  final _passed = <Sponsor>{};

  Future<void> show(Video? video) async {
    final round = ++_round;
    parts = const [];
    offer = null;
    _passed.clear();
    notifyListeners();
    if (video == null ||
        isCinema(video.id) ||
        !_settings.skipsSponsors ||
        _settings.sponsorExceptions.containsKey(video.channelId)) {
      return;
    }
    final found = await _find(video.id, {
      for (final kind in SponsorKind.values)
        if (_settings.sponsorAction(kind) != SponsorAction.nothing) kind,
    });
    if (round != _round) return;
    parts = [...found.where((part) => (part.end - part.start).inSeconds >= _settings.shortestSponsor)];
    notifyListeners();
  }

  /// Куда перемотать с этого места; `null` — играть дальше.
  Duration? check(Duration position) {
    if (!_settings.skipsSponsors) {
      _propose(null);
      return null;
    }
    // Отрезки пересекаются: тот, что велено пропускать, важнее соседа с кнопкой.
    final now = parts.where((part) => part.start <= position && position < part.end - _edge && !_passed.contains(part));
    Sponsor? first(SponsorAction action) =>
        now.where((part) => _settings.sponsorAction(part.kind) == action).firstOrNull;
    final skipped = first(SponsorAction.skip);
    _propose(skipped == null ? first(SponsorAction.offer) : null);
    if (skipped != null) _passed.add(skipped);
    return skipped?.end;
  }

  static bool reachesEnd(Duration place, Duration length) => length > Duration.zero && place >= length - _tail;

  void _propose(Sponsor? part) {
    if (offer == part) return;
    offer = part;
    notifyListeners();
  }

  /// Нажата кнопка «Пропустить».
  Duration? accept() {
    final part = offer;
    if (part != null) _passed.add(part);
    _propose(null);
    return part?.end;
  }
}
