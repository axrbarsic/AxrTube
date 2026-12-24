import 'dart:async';

import 'package:flutter/material.dart';

import '../app/look.dart';
import '../app/open_video.dart';
import '../app/services.dart';
import '../channel/relation_model.dart';
import '../feed/video.dart';

/// Название, канал, подписка и лайк. Без входа кнопок нет: YouTube их всё равно не примет.
class VideoHeader extends StatefulWidget {
  const VideoHeader({required this.video, super.key});

  final Video video;

  @override
  State<VideoHeader> createState() => _VideoHeaderState();
}

class _VideoHeaderState extends State<VideoHeader> {
  late final _account = Scope.of(context).account;
  late final _relation = RelationModel(Scope.of(context).channels);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _show();
  }

  @override
  void didUpdateWidget(VideoHeader old) {
    super.didUpdateWidget(old);
    _show();
  }

  void _show() => unawaited(_relation.show(_account.isSignedIn ? widget.video.id : null));

  @override
  void dispose() {
    _relation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _relation,
    builder: (context, _) {
      final known = _relation.relation, channel = widget.video.channelId ?? known?.channelId;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.video.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          SizedBox(
            height: 40,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: channel == null ? null : () => leavePlayerForChannel(context, channel, widget.video.channel),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${widget.video.channel}${channel == null ? '' : ' ›'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Look.quiet),
                      ),
                    ),
                  ),
                ),
                if (known != null) ...[
                  IconButton(
                    tooltip: known.isLiked ? 'Убрать лайк' : 'Нравится',
                    onPressed: _relation.toggleLike,
                    icon: Icon(
                      known.isLiked ? Icons.thumb_up : Icons.thumb_up_outlined,
                      size: 22,
                      color: known.isLiked ? Look.mint : null,
                    ),
                  ),
                  if (known.channelId != null)
                    TextButton(
                      onPressed: _relation.toggleSubscription,
                      child: Text(
                        known.isSubscribed ? 'Вы подписаны' : 'Подписаться',
                        style: TextStyle(color: known.isSubscribed ? Look.quiet : Look.mint),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (_relation.problem case final problem?)
            Text(problem, style: const TextStyle(color: Look.watched, fontSize: 12)),
        ],
      );
    },
  );
}
