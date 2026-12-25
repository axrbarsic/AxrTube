import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../app/services.dart';
import '../feed/wording.dart';
import '../look/look.dart';

/// Кусок текста: обычный, метка времени или ссылка.
typedef TextPiece = ({String text, Duration? time, Uri? link});

/// Текст, где метки времени перематывают ролик, а ссылки открываются в браузере.
class LinkedText extends StatefulWidget {
  const LinkedText(this.text, {super.key});

  final String text;

  static final _marks = RegExp(r'https?://[^\s]+|(?<![\d:])(?:\d{1,2}:)?\d{1,2}:\d{2}(?![\d:])');
  static final _tail = RegExp(r'[.,;:!?)»"]+$');

  static List<TextPiece> split(String text) {
    final pieces = <TextPiece>[];
    var place = 0;
    void add(int to) {
      if (to > place) pieces.add((text: text.substring(place, to), time: null, link: null));
    }

    for (final match in _marks.allMatches(text)) {
      add(match.start);
      final found = match[0]!, isLink = found.startsWith('http');
      // Точка в конце предложения частью адреса не является.
      final shown = isLink ? found.replaceFirst(_tail, '') : found;
      pieces.add((
        text: shown,
        time: isLink ? null : Wording.duration(shown),
        link: isLink ? Uri.tryParse(shown) : null,
      ));
      place = match.start + shown.length;
    }
    add(text.length);
    return pieces;
  }

  @override
  State<LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<LinkedText> {
  final _taps = <TapGestureRecognizer>[];
  late List<TextPiece> _pieces = LinkedText.split(widget.text);

  @override
  void didUpdateWidget(LinkedText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _pieces = LinkedText.split(widget.text);
  }

  void _drop() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  void _follow(TextPiece piece) {
    final services = Scope.of(context);
    if (piece.time case final time?) unawaited(services.playback.player.seek(time));
    if (piece.link case final link?) unawaited(services.device.openPage(link));
  }

  @override
  Widget build(BuildContext context) {
    _drop();
    final accent = TextStyle(color: Look.of(context).accent);
    return Text.rich(
      TextSpan(
        children: [
          for (final piece in _pieces)
            if (piece.time == null && piece.link == null)
              TextSpan(text: piece.text)
            else
              TextSpan(
                text: piece.text,
                style: accent,
                recognizer: (_taps..add(TapGestureRecognizer()..onTap = () => _follow(piece))).last,
              ),
        ],
      ),
      style: const TextStyle(fontSize: 14, height: 1.3),
    );
  }
}
