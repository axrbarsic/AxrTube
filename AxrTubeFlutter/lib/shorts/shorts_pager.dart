import 'dart:async';

import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../channel/channel.dart';
import '../channel/relation_model.dart';
import '../feed/marks.dart';
import '../feed/video.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../watch/comments_sheet.dart';
import '../player/player.dart';
import '../look/native_view.dart';

/// Открывает Shorts на весь экран поверх вкладок.
void openShorts(BuildContext context, List<Video> videos, Video first) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (page) => Material(
          color: Colors.black,
          child: ShortsPager(videos: videos, first: first, onClose: () => Navigator.of(page).pop()),
        ),
      ),
    );

/// Лента Shorts во весь экран: играет одна страница, остальные показывают обложку.
class ShortsPager extends StatefulWidget {
  const ShortsPager({required this.videos, this.first, this.onNearEnd, this.onClose, super.key});

  final List<Video> videos;
  final Video? first;
  final VoidCallback? onNearEnd, onClose;

  @override
  State<ShortsPager> createState() => _ShortsPagerState();
}

class _ShortsPagerState extends State<ShortsPager> {
  late int _place = widget.videos.indexWhere((video) => video.id == widget.first?.id).clamp(0, 1 << 30);
  late final _pages = PageController(initialPage: _place);
  late final Services _services = Scope.of(context);
  bool _isStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isStarted) return;
    _isStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _play(_place));
  }

  void _play(int place) {
    if (!mounted) return;
    setState(() => _place = place);
    unawaited(_services.playback.openShort(widget.videos[place]));
    if (place >= widget.videos.length - 3) widget.onNearEnd?.call();
  }

  @override
  void dispose() {
    // Уход из Shorts останавливает ролик, как смена вкладки в YouTube.
    final playback = _services.playback;
    if (playback.isShort) scheduleMicrotask(playback.close);
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      PageView.builder(
        controller: _pages,
        scrollDirection: Axis.vertical,
        itemCount: widget.videos.length,
        onPageChanged: _play,
        itemBuilder: (_, index) => _ShortPage(video: widget.videos[index], isActive: index == _place),
      ),
      if (widget.onClose case final close?)
        Positioned(
          left: 6,
          top: MediaQuery.paddingOf(context).top,
          child: IconPress(Icons.arrow_back_ios_new, label: 'Назад', onTap: close, color: Colors.white),
        ),
    ],
  );
}

class _ShortPage extends StatelessWidget {
  const _ShortPage({required this.video, required this.isActive});

  final Video video;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final playback = Scope.of(context).playback;
    return GestureDetector(
      onTap: isActive
          ? () {
              Touch.act();
              playback.player.toggle();
            }
          : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Picture(video.covers),
          if (isActive)
            ListenableBuilder(
              listenable: playback,
              builder: (_, _) => playback.current?.id != video.id
                  ? const SizedBox.shrink()
                  : ValueListenableBuilder(
                      valueListenable: playback.state,
                      builder: (_, state, _) => _live(state, isOpening: playback.isOpening, problem: playback.problem),
                    ),
            ),
          Positioned(left: 12, right: 76, bottom: 20, child: _About(video: video)),
          Positioned(
            right: 10,
            bottom: 26,
            child: _Actions(video: video, isActive: isActive),
          ),
          if (isActive)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: PlayingBar(playback: playback, track: Colors.transparent, height: 2),
            ),
        ],
      ),
    );
  }

  Widget _live(PlayerState state, {required bool isOpening, required String? problem}) {
    final isLoading = isOpening || state.isLoading, picture = state.picture;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (picture != null && !isLoading)
          ColoredBox(
            color: Colors.black,
            child: Center(
              child: AspectRatio(aspectRatio: picture.aspect, child: NativeView.video(picture.texture)),
            ),
          ),
        if (problem != null)
          Center(
            child: Text(
              problem,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white),
            ),
          )
        else if (isLoading)
          const Center(child: CircularProgressIndicator(color: Colors.white))
        else if (!state.isPlaying)
          const Icon(Icons.play_arrow, size: 72, color: Color(0xD9FFFFFF)),
      ],
    );
  }
}

const _shade = [Shadow(color: Color(0x99000000), blurRadius: 6)];

class _About extends StatelessWidget {
  const _About({required this.video});

  final Video video;

  @override
  Widget build(BuildContext context) => DefaultTextStyle.merge(
    style: const TextStyle(fontSize: 14, color: Colors.white, shadows: _shade),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        GestureDetector(
          onTap: channelOpener(context, video),
          child: Row(
            spacing: 8,
            children: [
              CardAvatar(video: video, size: 32, onTap: channelOpener(context, video)),
              Flexible(
                child: Text(
                  video.channel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      ],
    ),
  );
}

class _Actions extends StatefulWidget {
  const _Actions({required this.video, required this.isActive});

  final Video video;
  final bool isActive;

  @override
  State<_Actions> createState() => _ActionsState();
}

class _ActionsState extends State<_Actions> {
  late final Services _services = Scope.of(context);
  late final _relation = RelationModel(_services.channels);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ask();
  }

  @override
  void didUpdateWidget(_Actions old) {
    super.didUpdateWidget(old);
    _ask();
  }

  void _ask() {
    if (widget.isActive && _services.account.isSignedIn) unawaited(_relation.show(widget.video.id));
  }

  @override
  void dispose() {
    _relation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _relation,
    builder: (context, _) {
      final rating = _relation.relation?.rating;
      return Column(
        spacing: 22,
        children: [
          if (_services.account.isSignedIn) ...[
            _button(
              rating == Rating.like ? Icons.thumb_up : Icons.thumb_up_outlined,
              'Нравится',
              () => _relation.rate(Rating.like),
            ),
            _button(
              rating == Rating.dislike ? Icons.thumb_down : Icons.thumb_down_outlined,
              'Не нравится',
              () => _relation.rate(Rating.dislike),
            ),
          ],
          _button(Icons.comment_outlined, 'Комментарии', () => openComments(context, widget.video.id)),
          _button(
            Icons.reply,
            'Поделиться',
            () => _services.device.share('https://www.youtube.com/shorts/${widget.video.id}'),
          ),
        ],
      );
    },
  );

  Widget _button(IconData icon, String title, VoidCallback action) => Press(
    touch: Touch.act,
    onTap: action,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 56),
      child: Column(
        spacing: 4,
        children: [
          Transform.flip(
            flipX: icon == Icons.reply,
            child: Icon(icon, size: 31, color: Colors.white, shadows: _shade),
          ),
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Colors.white, shadows: _shade),
          ),
        ],
      ),
    ),
  );
}

/// Вкладка Shorts: лента с продолжением.
class ShortsTabMessage extends StatelessWidget {
  const ShortsTabMessage({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(
      onPressed: onRetry,
      child: Text(
        'Не удалось загрузить Shorts. Повторить',
        style: TextStyle(color: Look.of(context).accent, fontSize: 16),
      ),
    ),
  );
}
