import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../journal/journal.dart';
import '../look/look.dart';

/// Что занимает место на телефоне.
enum RoomPart {
  films('Скачанные фильмы', Color(0xFFFF453A)),
  supply('Запас просмотра фильмов', Color(0xFFFF9F0A)),
  saved('Скачанные ролики и звук', Look.cached),
  streams('Кэш роликов YouTube', Color(0xFFAF7BFF)),
  pictures('Обложки', Color(0xFF30C48D)),
  rest('Приложение и остальное', Color(0xFF8E8E93));

  const RoomPart(this.title, this.color);

  final String title;
  final Color color;
}

/// Сколько места заняло приложение и чем. Меряет, только пока это видно.
class RoomUse extends ChangeNotifier {
  RoomUse(this._services);

  static const _every = Duration(seconds: 10);

  final Services _services;
  Map<RoomPart, int> parts = const {};
  int free = 0;
  Timer? _timer;
  bool _isBusy = false, _isClosed = false;

  int get total => parts.values.fold(0, (sum, size) => sum + size);

  void watch({required bool isSeen}) {
    if (isSeen == (_timer != null)) return;
    _timer?.cancel();
    _timer = isSeen ? Timer.periodic(_every, (_) => unawaited(measure())) : null;
    if (isSeen) unawaited(measure());
  }

  Future<void> measure() async {
    if (_isBusy) return;
    _isBusy = true;
    try {
      final device = _services.device;
      final disk = await device.footprint(), room = await device.freeSpace();
      final streams = await _services.streams.size().catchError((_) => 0);
      if (_isClosed) return;
      free = room;
      parts = split(
        total: disk?.total ?? 0,
        films: disk?.films ?? 0,
        chosen: _chosen,
        saved: _services.library.size,
        streams: streams,
        pictures: _services.pictures.size,
      );
      notifyListeners();
    } on Exception catch (error) {
      const AppLog('Storage').notice('место не измерено: $error');
    } finally {
      _isBusy = false;
    }
  }

  /// Сколько скачано из того, что велели скачать; `null` — движок запаса не держит, и всё скачано по просьбе.
  int? get _chosen {
    final torrents = _services.films?.torrents;
    if (torrents == null || !torrents.canStream) return null;
    return torrents.all.fold<int>(
      0,
      (sum, one) =>
          sum + one.wanted.where((index) => index < one.done.length).fold(0, (part, at) => part + one.done[at]),
    );
  }

  static Map<RoomPart, int> split({
    required int total,
    required int films,
    required int? chosen,
    required int saved,
    required int streams,
    required int pictures,
  }) {
    final kept = min(films, chosen ?? films), known = films + saved + streams + pictures;
    return {
      RoomPart.films: kept,
      RoomPart.supply: films - kept,
      RoomPart.saved: saved,
      RoomPart.streams: streams,
      RoomPart.pictures: pictures,
      RoomPart.rest: max(0, total - known),
    };
  }

  @override
  void dispose() {
    _isClosed = true;
    _timer?.cancel();
    super.dispose();
  }
}
