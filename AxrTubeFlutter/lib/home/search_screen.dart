import 'dart:async';

import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../channel/channel.dart';
import '../feed/feed_view.dart';
import '../feed/video.dart';
import '../look/glass.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../shorts/shorts_pager.dart';
import '../youtube/video_link.dart';
import 'search_filters.dart';
import 'search_model.dart';
import 'voice_search.dart';

/// Поиск: пока набирают — подсказки, потом выдача. Вставленная ссылка сразу открывает ролик.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final Services _services = Scope.of(context);
  late final _model = SearchModel(_services.feeds, _services.channels, _services.memory);
  final _text = TextEditingController();
  late final _focus = FocusNode()..addListener(() => setState(() {}));

  @override
  void dispose() {
    _model.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _search(String text) {
    final query = text.trim();
    if (query.isEmpty) return;
    _focus.unfocus();
    // Слово из одиннадцати букв тоже похоже на номер ролика, поэтому номером считаем только ссылку.
    final id = query.contains('/') ? videoIdFrom(query) : null;
    if (id != null) return openVideo(context, Video(id: id, title: ''));
    _text.text = query;
    unawaited(_model.search(query));
  }

  /// Shorts из выдачи листаются во весь экран, как в ленте.
  void _open(Video video) => video.isShort
      ? openShorts(context, [..._model.results.videos.where((other) => other.isShort)], video)
      : openCard(context, video);

  void _type(String text) {
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _model.typed(text);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Look.of(context).background,
    child: SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: _model,
        builder: (context, _) => Column(
          children: [
            _bar(context),
            if (_model.query != null && !_model.filter.isDefault) ChosenFilters(model: _model),
            Expanded(child: _model.query == null || _focus.hasFocus ? _hints(context) : _results(context)),
          ],
        ),
      ),
    ),
  );

  Widget _bar(BuildContext context) {
    final look = Look.of(context);
    Widget button(IconData icon, String title, VoidCallback action) =>
        IconPress(icon, label: title, side: 42, size: 21.6, color: look.primary, onTap: action);
    return Container(
      height: 44,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(16)),
      child: Row(
        spacing: 2,
        children: [
          button(Icons.arrow_back_ios_new, 'Назад', () => Navigator.of(context).pop()),
          Expanded(
            child: TextField(
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 17, color: look.primary),
              decoration: InputDecoration(
                hintText: 'Введите запрос',
                hintStyle: TextStyle(color: look.secondary),
                border: InputBorder.none,
                // Поле отзывается на касание во всю высоту строки.
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                isDense: true,
              ),
              onChanged: _model.typed,
              onSubmitted: (text) {
                Touch.act();
                _search(text);
              },
            ),
          ),
          ListenableBuilder(
            listenable: _text,
            builder: (_, _) =>
                _text.text.isEmpty ? const SizedBox.shrink() : button(Icons.cancel, 'Очистить', () => _type('')),
          ),
          if (!_services.isDesk)
            button(Icons.mic, 'Голосовой поиск', () async {
              _focus.unfocus();
              final query = await openVoiceSearch(context);
              if (query != null && mounted) _search(query);
            }),
          button(
            _model.filter.isDefault ? Icons.tune : Icons.tune_rounded,
            'Фильтры',
            () => unawaited(openSearchFilters(context, _model)),
          ),
        ],
      ),
    );
  }

  Widget _hints(BuildContext context) {
    final look = Look.of(context), recent = _model.recent;
    return ListView(
      padding: EdgeInsets.only(bottom: TabBarHeight.of(context)),
      children: [
        if (recent.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text('Недавние', style: TextStyle(fontSize: 13, color: look.secondary)),
                ),
                Press(
                  touch: Touch.drop,
                  onTap: _model.forgetAll,
                  squeezes: false,
                  child: Text('Очистить', style: TextStyle(fontSize: 13, color: look.accent)),
                ),
              ],
            ),
          ),
        for (final text in recent)
          _hint(text, Icons.history, Icons.close, 'Удалить из истории', () => _model.forget(text)),
        for (final text in _model.hints)
          _hint(text, Icons.search, Icons.north_west, 'Дополнить запрос', () => _type(text)),
      ],
    );
  }

  /// Строка запускает поиск, а кнопка справа делает с запросом что-то ещё.
  Widget _hint(String text, IconData icon, IconData extra, String extraTitle, VoidCallback action) {
    final look = Look.of(context);
    return Row(
      children: [
        Expanded(
          child: Press(
            squeezes: false,
            touch: Touch.choice,
            onTap: () => _search(text),
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: const EdgeInsets.only(left: 16),
              child: Row(
                spacing: 16,
                children: [
                  Icon(icon, size: 22, color: look.secondary),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, color: look.primary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        IconPress(
          extra,
          label: extraTitle,
          size: 18,
          side: 46,
          color: look.secondary,
          touch: extra == Icons.close ? Touch.drop : Touch.choice,
          onTap: action,
        ),
      ],
    );
  }

  Widget _results(BuildContext context) => ListenableBuilder(
    listenable: _services.settings,
    builder: (context, _) => FeedList(
      onSelect: _open,
      feed: _model.results,
      insets: EdgeInsets.only(bottom: TabBarHeight.of(context)),
      header: [for (final channel in _model.channels) _ChannelRow(channel)],
      videos: [..._model.results.videos.where((video) => _services.settings.showShorts || !video.isShort)],
      onRefresh: _model.refresh,
      emptyText: 'Нет результатов для «${_model.query}»',
    ),
  );
}

/// Канал в начале выдачи.
class _ChannelRow extends StatelessWidget {
  const _ChannelRow(this.channel);

  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Press(
      onTap: () => openChannel(context, channel.id, channel.title),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 12, 12, 12),
        child: Row(
          spacing: 16,
          children: [
            Avatar(title: channel.title, size: 88, link: channel.picture),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    channel.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: look.primary),
                  ),
                  if (channel.about case final about?)
                    Text(about, maxLines: 2, style: TextStyle(fontSize: 12, color: look.secondary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
