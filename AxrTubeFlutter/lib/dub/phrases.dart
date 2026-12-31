import 'dart:math';

import 'package:flutter/foundation.dart';

import '../transcript/web_vtt.dart';

/// Одна фраза для голоса и её место в ролике.
typedef Phrase = ({Duration start, Duration end, String text});

/// Собирает из коротких реплик целые фразы: обрывки звучали бы рвано и без смысла.
abstract final class Phrases {
  static const _most = 170, _enough = 90;
  static const _pause = Duration(milliseconds: 900);
  static final _spaces = RegExp(r'\s+');
  static final _isEnd = RegExp(r'[.!?…。！？؟।]["»)」]?$');
  static final _isStop = RegExp(r'[,;:—]$');

  /// Пометки вроде «[Музыка]», знаки мелодии и стрелки говорящих вслух не читаются.
  static final _marks = RegExp(r'\[[^\]]*\]|\([^)]*(?:музык|аплодисмент|смех)[^)]*\)|[♪♫]|>{2,}', caseSensitive: false);

  static List<Phrase> of(List<Cue> source) {
    final cues = novel([
      for (final cue in source)
        if (cue.text.replaceAll(_marks, ' ').replaceAll(_spaces, ' ').trim() case final text
            when text.contains(RegExp(r'[\p{L}\p{N}]', unicode: true)))
          Cue(start: cue.start, end: cue.end, text: text),
    ]);
    final parts = <({Duration start, Duration end, String text})>[];
    for (final cue in cues) {
      final last = parts.lastOrNull;
      final isApart =
          last == null ||
          _isEnd.hasMatch(last.text) ||
          cue.start - last.end > _pause ||
          last.text.length > _enough && _isStop.hasMatch(last.text) ||
          last.text.length + cue.text.length > _most;
      if (isApart) {
        parts.add((start: cue.start, end: cue.end, text: cue.text));
      } else {
        parts.last = (start: last.start, end: cue.end, text: '${last.text} ${cue.text}');
      }
    }
    // Говорить можно до начала следующей фразы, но ждать её полминуты незачем.
    return [
      for (final (index, part) in parts.indexed)
        (
          start: part.start,
          end: index + 1 < parts.length ? parts[index + 1].start : part.end + const Duration(seconds: 3),
          text: part.text,
        ),
    ];
  }

  /// Распознанная речь повторяет конец прошлой реплики в начале следующей: оставляем только новое.
  static List<Cue> novel(List<Cue> cues) {
    List<String> words(String text) => [...text.split(_spaces).where((word) => word.isNotEmpty)];
    String bare(String word) =>
        word.toLowerCase().replaceAll(RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true), '');
    final result = <Cue>[];
    var before = const <String>[];
    for (final cue in cues) {
      final all = words(cue.text), now = [for (final word in all) bare(word)];
      var same = min(min(before.length, now.length), 32);
      while (same > 0 && !listEquals(before.sublist(before.length - same), now.sublist(0, same))) {
        same--;
      }
      before = now;
      if (same < all.length) result.add(Cue(start: cue.start, end: cue.end, text: all.skip(same).join(' ')));
    }
    return result;
  }

  /// Больше ли в тексте русских букв, чем латинских.
  static bool isRussian(Iterable<String> texts) {
    final text = texts.take(100).join();
    final russian = RegExp('[а-яё]', caseSensitive: false).allMatches(text).length;
    return russian > RegExp('[a-z]', caseSensitive: false).allMatches(text).length;
  }
}
