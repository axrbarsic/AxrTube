import 'dart:convert';
import 'dart:io';

import 'package:axrtube/feed/wording.dart';
import 'package:axrtube/transcript/transcript_panel.dart';
import 'package:axrtube/transcript/web_vtt.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ответы записаны с версии на Swift (`TwinsTests.swift`): здесь они должны быть такими же.
void main() {
  final contract = jsonDecode(File('../contracts/twins.json').readAsStringSync()) as Map<String, Object?>;

  List<Object?> lines(List<Cue> cues) => [
    for (final cue in cues) [cue.start.inMilliseconds, cue.end.inMilliseconds, cue.shownAt.inMilliseconds, cue.text],
  ];

  Object? answer(String name, Object? input) => switch ((name, input)) {
    ('number', final String text) => Wording.number(text),
    ('duration', final String text) => Wording.duration(text)?.inSeconds,
    ('isAge', final String text) => Wording.isAge(text),
    ('isViewCount', final String text) => Wording.isViewCount(text),
    ('views', final int count) => Wording.views(count),
    ('cues', final String text) => lines(WebVtt.read(text)),
    ('panel', final List<Object?> segments) => lines(
      TranscriptPanel.cues([
        for (final segment in segments.cast<List<Object?>>())
          (start: Duration(milliseconds: ((segment[0]! as num) * 1000).round()), text: segment[1]! as String),
      ]),
    ),
    _ => 'неизвестный вопрос',
  };

  for (final MapEntry(key: name, value: cases) in contract.entries) {
    test('как в Swift: $name', () {
      for (final example in (cases! as List<Object?>).cast<Map<String, Object?>>()) {
        expect(answer(name, example['in']), example['out'], reason: '${example['in']}');
      }
    });
  }
}
