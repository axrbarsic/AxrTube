import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../look/look.dart';
import '../look/press.dart';
import 'talk_desk.dart';
import 'talker.dart';

/// Перевод текста: напечатать, вставить или надиктовать.
class TalkTyping extends StatefulWidget {
  const TalkTyping(this.desk, {required this.insets, required this.onDictate, super.key});

  final TalkDesk desk;
  final EdgeInsets insets;
  final Future<void> Function(void Function(String text) put) onDictate;

  @override
  State<TalkTyping> createState() => _TalkTypingState();
}

class _TalkTypingState extends State<TalkTyping> {
  final _text = TextEditingController();
  (String, String)? _done;
  bool _isBusy = false;
  Talker get _talker => widget.desk.talker;

  @override
  void initState() {
    super.initState();
    _text.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (mounted && text.trim().isNotEmpty) _text.text = text;
  }

  Future<void> _translate() async {
    FocusScope.of(context).unfocus();
    setState(() => _isBusy = true);
    final done = await widget.desk.text.translate(_text.text.trim());
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _done = done ?? _done;
    });
  }

  void _dictate() => unawaited(
    widget.onDictate((words) {
      if (mounted) _text.text = [_text.text.trim(), words].where((one) => one.isNotEmpty).join(' ');
    }),
  );

  Future<void> _read((String, String) done) async {
    final packs = _talker.packs;
    if (packs.voice.isReady || await packs.bringVoice()) await _talker.voice.read(done.$1, done.$2);
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), hasText = _text.text.trim().isNotEmpty;
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(16, 8, 16, widget.insets.bottom + 24),
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(14)),
          child: TextField(
            controller: _text,
            minLines: 5,
            maxLines: 10,
            style: TextStyle(fontSize: 18, height: 1.35, color: look.primary),
            decoration: InputDecoration(
              hintText: 'Напечатайте, вставьте или надиктуйте',
              hintStyle: TextStyle(color: look.secondary),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.all(14),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _chip(look, Icons.content_paste, 'Вставить', () => unawaited(_paste())),
            _chip(look, _talker.isIdle ? Icons.mic_none : Icons.stop, switch (_talker.state) {
              TalkState.idle => 'Надиктовать',
              TalkState.fetching => 'Скачиваю: ${((_talker.packs.part ?? 0) * 100).floor()}%',
              _ => 'Хватит',
            }, _talker.isIdle ? _dictate : _talker.stop),
            if (hasText) _chip(look, Icons.close, 'Очистить', _text.clear),
          ],
        ),
        const SizedBox(height: 14),
        Press(
          onTap: hasText && !_isBusy ? () => unawaited(_translate()) : null,
          child: Container(
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: hasText ? look.chipSelected : look.chip,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Text(
              _isBusy ? 'Перевожу…' : 'Перевести',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: hasText ? look.chipSelectedText : look.secondary,
              ),
            ),
          ),
        ),
        if (_done case final done?) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(14)),
            child: SelectableText(done.$1, style: TextStyle(fontSize: 20, height: 1.4, color: look.primary)),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              _chip(look, Icons.copy, 'Скопировать', () => Clipboard.setData(ClipboardData(text: done.$1))),
              if (_talker.packs.canSay(done.$2))
                _chip(look, Icons.volume_up_outlined, 'Прочитать', () => unawaited(_read(done))),
            ],
          ),
        ],
      ],
    );
  }

  Widget _chip(Look look, IconData icon, String title, VoidCallback onTap) => Press(
    onTap: onTap,
    child: Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(22)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 7,
        children: [
          Icon(icon, size: 18, color: look.primary),
          Text(title, style: TextStyle(fontSize: 15, color: look.primary)),
        ],
      ),
    ),
  );
}
