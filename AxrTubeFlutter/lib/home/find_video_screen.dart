import 'package:flutter/material.dart';

import 'find_video_model.dart';

/// Первый экран пробы: ссылка на ролик и что по ней нашлось.
class FindVideoScreen extends StatefulWidget {
  const FindVideoScreen({required this.model, super.key});

  final FindVideoModel model;

  @override
  State<FindVideoScreen> createState() => _FindVideoScreenState();
}

class _FindVideoScreenState extends State<FindVideoScreen> {
  final _link = TextEditingController();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _find() => widget.model.find(_link.text, audioOnly: true);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('AxrTube')),
    body: ListenableBuilder(
      listenable: widget.model,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _link,
            decoration: const InputDecoration(labelText: 'Ссылка на ролик', border: OutlineInputBorder()),
            keyboardType: TextInputType.url,
            autocorrect: false,
            onSubmitted: (_) => _find(),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: widget.model.isSearching ? null : _find, child: const Text('Найти звук')),
          const SizedBox(height: 24),
          if (widget.model.isSearching) const Center(child: CircularProgressIndicator()),
          if (widget.model.problem case final problem?) Text(problem),
          if (widget.model.source case final source?)
            ListTile(title: Text(source.info.title), subtitle: Text(source.info.channel)),
        ],
      ),
    ),
  );
}
