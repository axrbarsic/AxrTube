import 'package:flutter/foundation.dart';

import '../youtube/errors.dart';
import 'video.dart';

typedef LoadPage = Future<VideoPage> Function({String? after});

/// Лента, которая подгружается по мере прокрутки.
class PagedFeed extends ChangeNotifier {
  PagedFeed(this._load);

  final LoadPage _load;
  String? _next;
  int _round = 0;
  bool _isClosed = false;

  List<Video> videos = const [];
  bool isLoading = false;
  bool needsSignIn = false;
  String? problem;

  bool get hasMore => _next != null;

  /// Прежние ролики остаются на экране, пока не придут новые.
  Future<void> refresh() => _read(null);

  Future<void> more() async {
    if (_next != null && !isLoading) await _read(_next);
  }

  Future<void> _read(String? after) async {
    final round = ++_round;
    isLoading = true;
    problem = null;
    notifyListeners();
    VideoPage? page;
    Object? failure;
    try {
      page = await _load(after: after);
    } on Exception catch (error) {
      failure = error;
    }
    if (_isClosed || round != _round) return;
    isLoading = false;
    needsSignIn = failure is SignInRequired;
    problem = failure?.toString();
    if (page != null) {
      final known = after == null ? <Video>[] : videos, ids = {for (final video in known) video.id};
      videos = [...known, ...page.videos.where((video) => ids.add(video.id))];
      _next = page.next == after ? null : page.next;
    } else if (needsSignIn) {
      videos = const [];
      _next = null;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _isClosed = true;
    super.dispose();
  }
}
