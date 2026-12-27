import 'dart:async';

import 'package:flutter/foundation.dart';

import '../cinema/cinema_file.dart';
import '../core/json.dart';
import '../player/playback.dart';
import '../youtube/client_profile.dart';
import '../youtube/innertube.dart';

/// Ссылка на другой ролик в последние секунды. Место и ширина — в процентах от картинки.
class EndCard {
  const EndCard({
    required this.videoId,
    required this.title,
    required this.picture,
    required this.left,
    required this.top,
    required this.width,
    required this.aspect,
    required this.start,
    required this.end,
  });

  final String videoId, title;
  final Uri? picture;
  final double left, top, width, aspect;
  final Duration start, end;

  bool isVisibleAt(Duration time) => time >= start && time <= end;

  /// Каналы, подписки и сайты плеер не показывает: только ролики.
  static List<EndCard> readAll(Json answer) => [
    for (final element in answer.at(['endscreen', 'endscreenRenderer', 'elements']).list)
      if (element['endscreenElementRenderer'] case final card when card['style'].string == 'VIDEO')
        if (card.at(['endpoint', 'watchEndpoint', 'videoId']).string case final id?)
          EndCard(
            videoId: id,
            title: card['title'].text ?? '',
            picture: card['image'].picture,
            left: card['left'].number ?? 0,
            top: card['top'].number ?? 0,
            width: card['width'].number ?? 20,
            aspect: (card['aspectRatio'].number ?? 16 / 9).clamp(0.1, 10),
            start: Duration(milliseconds: card['startMs'].integer ?? 0),
            end: Duration(milliseconds: card['endMs'].integer ?? 0),
          ),
  ];
}

/// Заставки играющего ролика. В боевом режиме их не спрашивают.
class EndCardsModel extends ChangeNotifier {
  EndCardsModel(this._playback, this._tube) {
    _playback.addListener(_changed);
    _changed();
  }

  final Playback _playback;
  final InnerTube _tube;
  String? _videoId;
  List<EndCard> _cards = const [];
  bool _isClosed = false;

  List<EndCard> at(Duration time) => _videoId == _playback.current?.id && !_playback.settings.combatMode
      ? [..._cards.where((card) => card.isVisibleAt(time))]
      : const [];

  void _changed() {
    final id = _playback.current?.id;
    // Сам ролик важнее: спрашиваем, когда он уже нашёлся.
    if (id == null || isCinema(id) || id == _videoId || _playback.source == null || _playback.settings.combatMode) {
      return;
    }
    _videoId = id;
    _cards = const [];
    unawaited(_load(id));
  }

  Future<void> _load(String id) async {
    try {
      final found = EndCard.readAll(await _tube.playerAnswer(id, ClientProfile.web));
      if (_isClosed || id != _videoId) return;
      _cards = found;
      notifyListeners();
    } on Exception {
      // Без заставок ролик смотрится так же.
    }
  }

  @override
  void dispose() {
    _isClosed = true;
    _playback.removeListener(_changed);
    super.dispose();
  }
}
