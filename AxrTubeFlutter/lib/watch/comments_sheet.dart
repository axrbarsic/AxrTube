import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../feed/feed_view.dart';
import '../look/glass.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/pictures.dart';
import 'comments.dart';
import 'comments_model.dart';
import 'linked_text.dart';

/// Комментарии выезжают снизу, ролик играет дальше.
void openComments(BuildContext context, String videoId) => unawaited(
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    builder: (sheet) => FractionallySizedBox(
      heightFactor: 0.7,
      child: CommentsPanel(videoId: videoId, onClose: () => Navigator.of(sheet).pop()),
    ),
  ),
);

/// Комментарии YouTube: порядок, бесконечный список, раскрывающиеся ответы.
class CommentsPanel extends StatefulWidget {
  const CommentsPanel({required this.videoId, required this.onClose, super.key});

  final String videoId;
  final VoidCallback onClose;

  @override
  State<CommentsPanel> createState() => _CommentsPanelState();
}

class _CommentsPanelState extends State<CommentsPanel> {
  late final CommentsModel _model = CommentsModel(Scope.of(context).comments, widget.videoId);
  bool _isStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isStarted) return;
    _isStarted = true;
    unawaited(_model.load());
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Look.of(context).background,
    child: ListenableBuilder(
      listenable: _model,
      builder: (context, _) => Column(
        children: [
          PanelHeader(title: 'Комментарии', onClose: widget.onClose, top: 12, bottom: 10),
          if (_model.orders.length > 1)
            ChipRow(
              items: _model.orders,
              selected: _model.order,
              title: (order) => order!.title,
              onSelect: (order) => order == _model.order || _model.isLoading ? null : _model.load(order),
            ),
          const Divider(height: 1),
          Expanded(child: _list(context)),
        ],
      ),
    ),
  );

  Widget _list(BuildContext context) {
    final look = Look.of(context), comments = _model.comments;
    if (_model.isLoading && comments.isEmpty) return const Center(child: Spinner());
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
      itemCount: comments.length + 2,
      separatorBuilder: (_, _) => const SizedBox(height: 18),
      itemBuilder: (context, index) {
        if (index == 0) {
          if (_model.didFail) return _button('Не удалось загрузить комментарии. Повторить', _model.retry);
          if (_model.isLoading) return const Spinner();
          return comments.isEmpty && _model.next == null
              ? Text('Комментариев пока нет', style: TextStyle(fontSize: 17, color: look.secondary))
              : const SizedBox.shrink();
        }
        if (index == comments.length + 1) return _tail();
        if (index == comments.length && !_model.didFailMore) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_model.more());
          });
        }
        final comment = comments[index - 1];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [_CommentRow(comment), ?_replies(comment.id)],
        );
      },
    );
  }

  Widget _tail() {
    if (_model.isLoadingMore) return const Spinner();
    if (_model.next == null || _model.isLoading) return const SizedBox.shrink();
    return _button(_model.didFailMore ? 'Не удалось загрузить ещё. Повторить' : 'Ещё комментарии', _model.more);
  }

  Widget? _replies(String id) {
    final list = _model.repliesTo(id);
    if (list == null) return null;
    final title = list.didFail
        ? 'Не удалось загрузить ответы. Повторить'
        : list.comments.isEmpty
        ? _model.labelOf(id)
        : 'Ещё ответы';
    return Padding(
      padding: const EdgeInsets.only(left: 46),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 14,
        children: [
          for (final reply in list.comments) _CommentRow(reply),
          if (list.next != null) _button(list.isLoading ? 'Загружаю…' : title, () => _model.moreReplies(id)),
        ],
      ),
    );
  }

  Widget _button(String title, VoidCallback action) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: action,
    child: Text(
      title,
      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Look.of(context).accent),
    ),
  );
}

/// Заголовок панели под роликом с крестиком.
class PanelHeader extends StatelessWidget {
  const PanelHeader({required this.title, required this.onClose, this.extra, this.top = 8, this.bottom = 8, super.key});

  final String title;

  /// `null` — закрывать нечего.
  final VoidCallback? onClose;
  final double top, bottom;
  final Widget? extra;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, top, 16, bottom),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ),
        ?extra,
        if (onClose != null)
          IconPress(
            Icons.close,
            label: 'Закрыть',
            size: 20.4,
            side: 40,
            color: Look.of(context).primary,
            onTap: onClose,
          ),
      ],
    ),
  );
}

class _CommentRow extends StatelessWidget {
  const _CommentRow(this.comment);

  final Comment comment;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), small = TextStyle(fontSize: 12, color: look.secondary);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Avatar(title: comment.author.replaceFirst('@', ''), size: 32, link: comment.picture),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 5,
            children: [
              Text([comment.author, comment.published].where((part) => part.isNotEmpty).join(' · '), style: small),
              LinkedText(comment.text),
              if (comment.likes.isNotEmpty)
                Row(
                  spacing: 5,
                  children: [
                    Icon(Icons.thumb_up_outlined, size: 13, color: look.secondary),
                    Text(comment.likes, style: small),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}
