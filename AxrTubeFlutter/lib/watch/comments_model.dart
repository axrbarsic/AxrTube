import 'package:flutter/foundation.dart';

import 'comments.dart';

/// Ответы под одним комментарием.
class ReplyList {
  List<Comment> comments = const [];
  String? next;
  bool isLoading = false, didFail = false;
}

/// Комментарии ролика: порядок, страницы и ответы. Экран только показывает.
class CommentsModel extends ChangeNotifier {
  CommentsModel(this._source, this.videoId);

  final Comments _source;
  final String videoId;

  List<Comment> comments = const [];
  List<CommentOrder> orders = const [];
  CommentOrder? order;
  String? next;
  bool isLoading = false, isLoadingMore = false, didFail = false, didFailMore = false;
  final _replies = <String, ReplyList>{}, _labels = <String, String>{};
  CommentOrder? _asked;
  int _round = 0;

  ReplyList? repliesTo(String id) => _replies[id];
  String labelOf(String id) => _labels[id] ?? 'Ответы';

  Future<void> retry() => load(_asked);

  /// Прежний порядок и строки остаются, пока не придут новые.
  Future<void> load([CommentOrder? wanted]) async {
    final round = ++_round;
    _asked = wanted;
    isLoading = true;
    isLoadingMore = false;
    didFail = false;
    notifyListeners();
    try {
      final page = wanted == null ? await _source.of(videoId) : await _source.page(wanted.token);
      if (round != _round) return;
      _replies.clear();
      _labels.clear();
      comments = page.comments;
      next = page.next;
      if (page.orders.isNotEmpty) orders = page.orders;
      order = wanted ?? orders.firstOrNull;
      _take(page);
      didFailMore = false;
    } on Exception {
      if (round != _round) return;
      didFail = true;
    }
    isLoading = false;
    notifyListeners();
  }

  void _take(CommentsPage page) {
    page.replies.forEach((id, token) => _replies.putIfAbsent(id, () => ReplyList()..next = token));
    _labels.addAll(page.labels);
  }

  Future<void> more() async {
    final token = next, round = _round;
    if (token == null || isLoading || isLoadingMore) return;
    isLoadingMore = true;
    didFailMore = false;
    notifyListeners();
    try {
      final page = await _source.page(token);
      if (round != _round) return;
      comments = _joined(comments, page.comments);
      _take(page);
      next = page.next == token ? null : page.next;
    } on Exception {
      if (round != _round) return;
      didFailMore = true;
    }
    isLoadingMore = false;
    notifyListeners();
  }

  Future<void> moreReplies(String id) async {
    final list = _replies[id], token = list?.next, round = _round;
    if (list == null || token == null || list.isLoading) return;
    list
      ..isLoading = true
      ..didFail = false;
    notifyListeners();
    try {
      final page = await _source.page(token);
      if (round != _round) return;
      list
        ..comments = _joined(list.comments, page.comments)
        ..next = page.next == token ? null : page.next;
    } on Exception {
      if (round != _round) return;
      list.didFail = true;
    }
    list.isLoading = false;
    notifyListeners();
  }

  static List<Comment> _joined(List<Comment> old, List<Comment> fresh) {
    final ids = {for (final comment in old) comment.id};
    return [...old, ...fresh.where((comment) => ids.add(comment.id))];
  }

  /// Экран закрыт: ответы, которые ещё в пути, больше не нужны.
  @override
  void dispose() {
    _round = -1;
    super.dispose();
  }
}
