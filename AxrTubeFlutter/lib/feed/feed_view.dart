import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../look/look.dart';
import 'card_grid.dart';
import 'card_skeleton.dart';
import 'paged_feed.dart';
import 'playlist_screen.dart';
import 'video.dart';
import 'video_card.dart';

/// Нажатие на карточку: плейлист открывается списком, ролик — в плеере.
void openCard(BuildContext context, Video video) => video.isPlaylist
    ? Scope.of(context).pages.open(PlaylistScreen(id: video.id, title: video.title))
    : openVideo(context, video);

/// Лента карточек: подгрузка у конца, обновление жестом, заготовки и сообщения.
class FeedList extends StatelessWidget {
  const FeedList({
    required this.feed,
    required this.insets,
    required this.videos,
    this.controller,
    this.header = const [],
    this.shelf,
    this.isRow = false,
    this.playlistId,
    this.onRefresh,
    this.emptyText = 'Здесь пока ничего нет',
    this.empty,
    this.wrap,
    this.onSelect,
    super.key,
  });

  /// После стольких карточек стоит полка Shorts.
  static const _shelfPlace = 2;

  final PagedFeed feed;
  final EdgeInsets insets;

  /// Что из ленты показывать: часть роликов может быть скрыта настройками.
  final List<Video> videos;
  final ScrollController? controller;
  final List<Widget> header;
  final Widget? shelf;
  final bool isRow;
  final String? playlistId;
  final Future<void> Function()? onRefresh;
  final String emptyText;

  /// Своё сообщение вместо пустой ленты.
  final Widget? empty;
  final Widget Function(Video video, Widget card)? wrap;

  /// Что делает касание, если не просто открывает ролик.
  final ValueChanged<Video>? onSelect;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, place) =>
        _list(context, isRow || Scope.of(context).settings.combatMode ? 1 : columnsFor(place.maxWidth)),
  );

  Widget _list(BuildContext context, int columns) => RefreshIndicator(
    onRefresh: onRefresh ?? feed.refresh,
    color: Look.of(context).primary,
    backgroundColor: Look.of(context).elevated,
    edgeOffset: insets.top,
    child: CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      slivers: [
        SliverPadding(padding: EdgeInsets.only(top: insets.top)),
        for (final item in header) SliverToBoxAdapter(child: item),
        if (videos.isEmpty && shelf == null)
          SliverToBoxAdapter(child: _empty(context, columns))
        else ...[
          if (feed.problem case final problem?) SliverToBoxAdapter(child: _Problem(problem)),
          if (shelf == null)
            _cards(0, videos.length, columns)
          else ...[
            _cards(0, videos.length.clamp(0, columns == 1 ? _shelfPlace : columns), columns),
            SliverToBoxAdapter(child: shelf),
            _cards(videos.length.clamp(0, columns == 1 ? _shelfPlace : columns), videos.length, columns),
          ],
          SliverToBoxAdapter(child: _tail(context)),
        ],
        SliverPadding(padding: EdgeInsets.only(bottom: insets.bottom)),
      ],
    ),
  );

  Widget _cards(int from, int to, int columns) => CardGrid(
    count: to - from,
    columns: columns,
    card: (context, index) {
      final place = from + index, video = videos[place];
      if (place >= videos.length - 5 && feed.hasMore && !feed.didFailMore) {
        WidgetsBinding.instance.addPostFrameCallback((_) => feed.more());
      }
      final card = VideoCard(
        key: ValueKey(video.id),
        video: video,
        isRow: isRow,
        playlistId: playlistId,
        onSelect: () => onSelect == null ? openCard(context, video) : onSelect!(video),
      );
      return wrap?.call(video, card) ?? card;
    },
  );

  Widget _empty(BuildContext context, int columns) {
    if (feed.isLoading || feed.loadedAt == null && feed.problem == null) {
      return Column(
        children: [
          for (var row = 0; row < 3; row++)
            Row(children: [for (var place = 0; place < columns; place++) const Expanded(child: CardSkeleton())]),
        ],
      );
    }
    if (feed.problem case final problem?) {
      return FeedMessage(text: problem, button: 'Повторить', onPressed: feed.refresh);
    }
    if (feed.isLoadingMore) return const Spinner();
    if (feed.hasMore) {
      return FeedMessage(
        text: feed.didFailMore ? 'Не удалось загрузить ещё' : 'На этой странице нет подходящих роликов',
        button: feed.didFailMore ? 'Повторить' : 'Загрузить ещё',
        onPressed: feed.more,
      );
    }
    return empty ?? FeedMessage(text: emptyText, button: 'Обновить', onPressed: feed.refresh);
  }

  Widget _tail(BuildContext context) {
    if (feed.isLoadingMore) return const Spinner();
    if (!feed.hasMore || feed.isLoading) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: TextButton(
        onPressed: feed.more,
        child: Text(
          feed.didFailMore ? 'Не удалось загрузить ещё. Повторить' : 'Загрузить ещё',
          style: TextStyle(fontSize: 17, color: Look.of(context).accent, fontWeight: FontWeight.w400),
        ),
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 13, color: Look.of(context).secondary),
    ),
  );
}

class Spinner extends StatelessWidget {
  const Spinner({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(16),
    child: Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator())),
  );
}

/// Сообщение по центру и одно действие: для пустых лент и ошибок.
class FeedMessage extends StatelessWidget {
  const FeedMessage({required this.text, required this.button, required this.onPressed, super.key});

  final String text, button;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 64),
      child: Column(
        spacing: 14,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: look.primary),
          ),
          GestureDetector(
            onTap: onPressed,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(18)),
              child: Center(
                widthFactor: 1,
                child: Text(
                  button,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: look.primary),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
