import 'dart:async';

import 'package:flutter/material.dart';

import '../app/open_video.dart';
import '../app/services.dart';
import '../feed/feed_view.dart';
import '../feed/video.dart';
import '../youtube/video_link.dart';

/// Поиск с подсказками. Вставленная ссылка сразу открывает ролик.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _pause = Duration(milliseconds: 250);

  final _text = TextEditingController(), _focus = FocusNode();
  Timer? _typing;
  int _question = 0;
  List<String> _hints = const [];
  String? _query;

  @override
  void dispose() {
    _typing?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(_pause, () => unawaited(_ask(text)));
    if (_query != null) setState(() => _query = null);
  }

  Future<void> _ask(String text) async {
    final question = ++_question;
    var hints = const <String>[];
    if (text.trim().isNotEmpty) {
      try {
        hints = await Scope.of(context).feeds.suggestions(text);
      } on Exception {
        return; // без подсказок искать всё равно можно
      }
    }
    if (mounted && question == _question) setState(() => _hints = hints);
  }

  void _search(String text) {
    final query = text.trim();
    if (query.isEmpty) return;
    _typing?.cancel();
    _question++;
    _focus.unfocus();
    // Слово из одиннадцати букв тоже похоже на номер ролика, поэтому номером считаем только ссылку.
    final id = query.contains('/') ? videoIdFrom(query) : null;
    if (id != null) return openVideo(context, Video(id: id, title: ''));
    _text.text = query;
    setState(() => _query = query);
  }

  @override
  Widget build(BuildContext context) {
    final query = _query;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _text,
          focusNode: _focus,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: 'Поиск или ссылка', border: InputBorder.none),
          onChanged: _typed,
          onSubmitted: _search,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Очистить',
            onPressed: () {
              _text.clear();
              _typed('');
              _focus.requestFocus();
            },
          ),
        ],
      ),
      body: query != null
          ? FeedView(
              key: ValueKey(query),
              load: ({after}) => Scope.of(context).feeds.search(query, after: after),
            )
          : ListView(
              children: [
                for (final hint in _hints)
                  ListTile(leading: const Icon(Icons.search), title: Text(hint), onTap: () => _search(hint)),
              ],
            ),
    );
  }
}
