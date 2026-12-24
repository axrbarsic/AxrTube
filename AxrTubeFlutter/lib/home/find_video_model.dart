import 'package:flutter/foundation.dart';

import '../youtube/source_resolver.dart';
import '../youtube/video_link.dart';

/// Состояние экрана пробы: ссылка, поиск источника, итог.
class FindVideoModel extends ChangeNotifier {
  FindVideoModel(this._resolve);

  final Future<PlayableSource> Function(String videoId, {bool audioOnly}) _resolve;
  int _search = 0;
  bool _closed = false;

  bool isSearching = false;
  PlayableSource? source;
  String? problem;

  Future<void> find(String input, {bool audioOnly = false}) async {
    final search = ++_search;
    final id = videoIdFrom(input);
    source = null;
    problem = id == null ? 'Это не похоже на ссылку YouTube' : null;
    isSearching = id != null;
    notifyListeners();
    if (id == null) return;

    PlayableSource? found;
    String? failure;
    try {
      found = await _resolve(id, audioOnly: audioOnly);
    } on Exception catch (error) {
      failure = '$error';
    }
    // Пока искали, человек мог спросить другой ролик или уйти.
    if (_closed || search != _search) return;
    source = found;
    problem = failure;
    isSearching = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
