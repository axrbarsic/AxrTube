import 'dart:async';

import 'package:flutter/material.dart';

import '../youtube/errors.dart';
import '../app/open_video.dart';
import '../app/services.dart';
import '../feed/feed_view.dart';
import '../feed/video_card.dart';
import '../home/chrome.dart';
import '../settings/rows.dart';
import 'rss_feeds.dart';

class RssScreen extends StatefulWidget {
  const RssScreen({super.key});

  @override
  State<RssScreen> createState() => _RssScreenState();
}

class _RssScreenState extends State<RssScreen> {
  late final Services _services = Scope.of(context);
  late final RssFeeds _feeds = _services.rss;
  bool _isStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isStarted) return;
    _isStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_feeds.load()));
  }

  void _edit() => unawaited(
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => FractionallySizedBox(heightFactor: 0.85, child: _Editor(feeds: _feeds)),
    ),
  );

  @override
  Widget build(BuildContext context) => SubPage(
    title: 'RSS-ленты',
    actions: [IconButton(icon: const Icon(Icons.list), tooltip: 'Каналы', onPressed: _edit)],
    builder: (context, insets) => RefreshIndicator(
      onRefresh: _feeds.load,
      child: ListenableBuilder(
        listenable: Listenable.merge([_feeds, _services.settings]),
        builder: (context, _) {
          final showsShorts = _services.settings.showShorts;
          final videos = [..._feeds.videos.where((video) => showsShorts || !video.isShort)];
          return ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: insets,
            itemCount: videos.length + 1,
            itemBuilder: (context, index) => index < videos.length
                ? VideoCard(
                    key: ValueKey(videos[index].id),
                    video: videos[index],
                    onSelect: () => openVideo(context, videos[index]),
                  )
                : _footer(isEmpty: videos.isEmpty),
          );
        },
      ),
    ),
  );

  Widget _footer({required bool isEmpty}) {
    if (_feeds.isLoading) return isEmpty ? const Spinner() : const SizedBox.shrink();
    if (_feeds.didFail) {
      return FeedMessage(text: 'Не все ленты открылись', button: 'Повторить', onPressed: _feeds.load);
    }
    if (_feeds.feeds.isEmpty) {
      return FeedMessage(
        text: 'Добавьте канал ссылкой, и его ролики появятся здесь без входа в аккаунт',
        button: 'Добавить канал',
        onPressed: _edit,
      );
    }
    return isEmpty
        ? FeedMessage(text: 'Новых роликов нет', button: 'Обновить', onPressed: _feeds.load)
        : const SizedBox.shrink();
  }
}

/// Добавить канал, временно выключить или удалить.
class _Editor extends StatefulWidget {
  const _Editor({required this.feeds});

  final RssFeeds feeds;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _link = TextEditingController();
  String? _problem;
  bool _isAdding = false;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_isAdding || _link.text.isEmpty) return;
    setState(() {
      _isAdding = true;
      _problem = null;
    });
    String? problem;
    try {
      await widget.feeds.add(_link.text);
      _link.clear();
    } on Exception catch (error) {
      problem = reasonOf(error);
    }
    if (!mounted) return;
    setState(() {
      _isAdding = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.feeds, _link]),
    builder: (context, _) => ListView(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom + 24),
      children: [
        Row(
          children: [
            const SizedBox(width: 80),
            const Expanded(
              child: Text(
                'Каналы RSS',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
            ),
            SizedBox(
              width: 80,
              child: TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Готово')),
            ),
          ],
        ),
        SettingsSection(
          note: _problem,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _link,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(hintText: 'Ссылка на канал', border: InputBorder.none),
                onSubmitted: (_) => unawaited(_add()),
              ),
            ),
            ActionRow(
              title: _isAdding ? 'Проверяю…' : 'Добавить',
              onTap: _isAdding || _link.text.isEmpty ? null : _add,
            ),
          ],
        ),
        if (widget.feeds.feeds.isNotEmpty)
          SettingsSection(
            note: 'Чтобы удалить канал, смахните его влево.',
            children: [
              for (final feed in widget.feeds.feeds)
                Dismissible(
                  key: ValueKey(feed.channelId),
                  direction: DismissDirection.endToStart,
                  background: const ColoredBox(color: Color(0xFFFF453A)),
                  onDismissed: (_) => unawaited(widget.feeds.remove(feed.channelId)),
                  child: SwitchRow(
                    title: feed.title,
                    value: feed.isActive,
                    onChanged: (isOn) => unawaited(widget.feeds.setActive(feed.channelId, isOn: isOn)),
                  ),
                ),
            ],
          ),
      ],
    ),
  );
}
