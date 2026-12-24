import 'dart:async';

import 'package:flutter/foundation.dart';

import '../player/player.dart';
import '../youtube/source_resolver.dart';
import '../youtube/video_link.dart';

typedef Resolve = Future<PlayableSource> Function(String videoId, {bool audioOnly});

/// Состояние экрана пробы: ссылка, поиск источника, что играет.
class FindVideoModel extends ChangeNotifier {
  FindVideoModel(this._resolve, this.player) {
    _watching = player.states.listen((state) {
      playback = state;
      if (state.error case final error?) problem = 'Не играет: $error';
      notifyListeners();
    });
  }

  final Resolve _resolve;
  final Player player;
  late final StreamSubscription<PlayerState> _watching;
  int _search = 0;
  bool _closed = false;

  bool isSearching = false;
  PlayableSource? source;
  PlayerState playback = const PlayerState();
  String? problem;

  /// Находит звук ролика и сразу включает его.
  Future<void> play(String input) async {
    final search = ++_search;
    final id = videoIdFrom(input);
    problem = id == null ? 'Это не похоже на ссылку YouTube' : null;
    isSearching = id != null;
    notifyListeners();
    if (id == null) return;

    PlayableSource? found;
    String? failure;
    try {
      found = await _resolve(id, audioOnly: true);
      // Пока искали, человек мог спросить другой ролик или уйти.
      if (_closed || search != _search) return;
      await player.open(found);
    } on Exception catch (error) {
      failure = '$error';
    }
    if (_closed || search != _search) return;
    source = found ?? source;
    problem = failure;
    isSearching = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(_watching.cancel());
    super.dispose();
  }
}
