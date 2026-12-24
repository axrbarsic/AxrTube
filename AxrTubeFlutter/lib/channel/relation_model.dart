import 'package:flutter/foundation.dart';

import 'channel.dart';
import 'channels.dart';

/// Подписка и лайк играющего ролика. Кнопка меняется сразу, а при отказе YouTube возвращается.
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
      // Без этих кнопок ролик всё равно играет.
      debugPrint('Подписка и лайк неизвестны: $error');
    }
  }

  Future<void> toggleSubscription() async {
    final now = relation, channel = now?.channelId;
    if (now == null || channel == null) return;
    final wanted = Relation(channelId: channel, isSubscribed: !now.isSubscribed, isLiked: now.isLiked);
    await _change(now, wanted, () => _channels.subscribe(channel, isOn: wanted.isSubscribed));
  }

  Future<void> toggleLike() async {
    final now = relation, video = _videoId;
    if (now == null || video == null) return;
    final wanted = Relation(channelId: now.channelId, isSubscribed: now.isSubscribed, isLiked: !now.isLiked);
    await _change(now, wanted, () => _channels.like(video, isOn: wanted.isLiked));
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
        problem = '$error';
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
