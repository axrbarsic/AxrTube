import 'package:flutter/material.dart';

import '../account/sign_in_screen.dart';
import '../app/look.dart';
import '../app/services.dart';
import 'paged_feed.dart';
import 'video_card.dart';

/// Лента с подгрузкой, обновлением жестом и понятными пустыми состояниями.
class FeedView extends StatefulWidget {
  const FeedView({required this.load, this.header, super.key});

  final LoadPage load;
  final Widget? header;

  @override
  State<FeedView> createState() => _FeedViewState();
}

class _FeedViewState extends State<FeedView> with AutomaticKeepAliveClientMixin {
  late final _feed = PagedFeed(widget.load);
  late final _account = Scope.of(context).account;
  bool? _wasSignedIn;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_wasSignedIn != null) return;
    _wasSignedIn = _account.isSignedIn;
    _account.addListener(_accountChanged);
    _feed.refresh();
  }

  /// После входа или выхода лента другая.
  void _accountChanged() {
    if (_wasSignedIn == _account.isSignedIn) return;
    _wasSignedIn = _account.isSignedIn;
    _feed.refresh();
  }

  @override
  void dispose() {
    _account.removeListener(_accountChanged);
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: _feed,
      builder: (context, _) => RefreshIndicator(
        onRefresh: _feed.refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (widget.header case final header?) SliverToBoxAdapter(child: header),
            SliverFixedExtentList.builder(
              itemExtent: VideoCard.height,
              itemCount: _feed.videos.length,
              itemBuilder: (context, index) {
                if (index >= _feed.videos.length - 6 && _feed.problem == null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _feed.more();
                  });
                }
                return VideoCard(video: _feed.videos[index], from: _feed.videos);
              },
            ),
            if (_feed.videos.isEmpty)
              SliverFillRemaining(hasScrollBody: false, child: _empty(context))
            else
              SliverToBoxAdapter(child: _tail()),
          ],
        ),
      ),
    );
  }

  Widget _empty(BuildContext context) {
    if (_feed.isLoading) return const Center(child: CircularProgressIndicator());
    return Notice(
      text: _feed.problem ?? 'Здесь пока пусто',
      button: _feed.needsSignIn ? 'Войти' : 'Обновить',
      onPressed: _feed.needsSignIn ? () => openSignIn(context) : _feed.refresh,
    );
  }

  Widget _tail() => SizedBox(
    height: 72,
    child: Center(
      child: _feed.problem != null
          ? TextButton(
              onPressed: _feed.hasMore ? _feed.more : _feed.refresh,
              child: Text('${_feed.problem}. Повторить'),
            )
          : (_feed.isLoading ? const CircularProgressIndicator() : null),
    ),
  );
}

/// Сообщение вместо списка и, если нужно, одна кнопка.
class Notice extends StatelessWidget {
  const Notice({required this.text, this.button, this.onPressed, super.key});

  final String text;
  final String? button;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Look.quiet),
          ),
          if (button case final button?) FilledButton(onPressed: onPressed, child: Text(button)),
        ],
      ),
    ),
  );
}
