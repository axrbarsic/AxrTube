import 'package:flutter/foundation.dart';
import '../youtube/errors.dart';
import '../journal/journal.dart';

import 'channel.dart';
import 'channels.dart';

/// Оценка играющего ролика. Кнопка меняется сразу, а при отказе YouTube возвращается.
class RelationModel extends ChangeNotifier {
  RelationModel(this._channels);

  final Channels _channels;
  String? _videoId;
  Relation? relation;
  String? problem;
  bool _isBusy = false, _isClosed = false;

  Future<void> show(String? videoId) async {
    if (videoId == _videoId) return;
    _videoId = videoId;
    relation = null;
    problem = null;
    if (videoId == null) return;
    try {
      final found = await _channels.relation(videoId);
      if (_isClosed || videoId != _videoId) return;
      relation = found;
      notifyListeners();
    } on Exception catch (error) {
      // Без этой кнопки ролик всё равно играет.
      const AppLog('Watch').notice('Оценка неизвестна: $error');
    }
  }

  /// Повторное нажатие на ту же оценку её снимает.
  Future<void> rate(Rating pressed) async {
    final now = relation, video = _videoId;
    if (now == null || video == null) return;
    final wanted = Relation(rating: now.rating == pressed ? Rating.none : pressed);
    await _change(now, wanted, () => _channels.rate(video, wanted.rating));
  }

  Future<void> _change(Relation before, Relation wanted, Future<void> Function() ask) async {
    if (_isBusy) return;
    final video = _videoId;
    _isBusy = true;
    relation = wanted;
    problem = null;
    notifyListeners();
    try {
      await ask();
    } on Exception catch (error) {
      if (video == _videoId) {
        relation = before;
        problem = reasonOf(error);
      }
    }
    _isBusy = false;
    if (!_isClosed) notifyListeners();
  }

  @override
  void dispose() {
    _isClosed = true;
    super.dispose();
  }
}
