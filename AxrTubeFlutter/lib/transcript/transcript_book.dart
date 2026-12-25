import 'dart:math';

import 'package:flutter/foundation.dart';

import '../feed/video.dart';
import '../feed/wording.dart';
import 'web_vtt.dart';

typedef Paragraph = ({Duration start, String text});

/// Раздел стенограммы: пять минут ролика.
typedef Section = ({Duration start, List<Paragraph> paragraphs});

/// Стенограмма, собранная из реплик в разделы и абзацы: её читают и копируют целиком.
class TranscriptBook {
  const TranscriptBook(this.video, this.sections, this.language);

  /// `code` — язык дорожки; у сохранённого текста он неизвестен и виден по буквам.
  factory TranscriptBook.of(Video video, List<Cue> source, {String? code}) {
    final cues = _novel(source);
    final sections = <Section>[];
    for (final paragraph in _paragraphs(cues)) {
      final part = paragraph.start.inSeconds ~/ _sectionSeconds;
      if (sections.isEmpty || sections.last.start.inSeconds ~/ _sectionSeconds != part) {
        sections.add((start: paragraph.start, paragraphs: [paragraph]));
      } else {
        sections.last.paragraphs.add(paragraph);
      }
    }
    final isRussian = cues.take(20).any((cue) => cue.text.contains(RegExp('[а-яё]', caseSensitive: false)));
    return TranscriptBook(video, sections, switch ((code ?? (isRussian ? 'ru' : 'en')).split('-').first) {
      'ru' => 'Русский',
      'en' => 'English',
      final other => other,
    });
  }

  /// Распознанная речь повторяет конец прошлой реплики в начале следующей: оставляем только новое.
  static List<Cue> _novel(List<Cue> cues) {
    List<String> words(String text) => [...text.split(RegExp(r'\s+')).where((word) => word.isNotEmpty)];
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

  static const _sectionSeconds = 300;

  /// Абзац заканчивается на точке, если уже набрал слова; длиннее предела не бывает.
  static const _fewest = 35, _enough = 75, _most = 120;

  /// Язык словом.
  final String language;
  final Video video;
  final List<Section> sections;

  static List<Paragraph> _paragraphs(List<Cue> cues) {
    final result = <Paragraph>[];
    var group = <Cue>[], words = 0;
    void flush() {
      final text = group.map((cue) => cue.text).join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isNotEmpty) result.add((start: group.first.start, text: text));
      group = [];
      words = 0;
    }

    for (final cue in cues) {
      final count = cue.text.split(RegExp(r'\s+')).length;
      if (group.isNotEmpty) {
        final first = group.first.start, last = group.last;
        final span = cue.start - first;
        final isPhraseOver =
            words >= _fewest && RegExp(r'[.!?;:…]$').hasMatch(last.text) && span >= const Duration(seconds: 20);
        final isBreak = isPhraseOver && (words >= _enough || span >= const Duration(seconds: 45));
        final isOther = first.inSeconds ~/ _sectionSeconds != cue.start.inSeconds ~/ _sectionSeconds;
        if (isBreak || isOther || words + count > _most || cue.start - last.end > const Duration(seconds: 4)) flush();
      }
      group.add(cue);
      words += count;
    }
    flush();
    return result;
  }

  /// Весь текст для буфера обмена.
  String text({required DateTime at}) => [
    video.title.isEmpty ? 'Стенограмма' : video.title,
    video.channel,
    '${video.link}',
    'Язык: $language',
    'Длительность: ${stamp(video.duration ?? Duration.zero)}',
    'Создано: ${_moment(at)}',
    '',
    'Оглавление',
    for (final (place, section) in sections.indexed) 'Раздел ${place + 1}, ${stamp(section.start)}',
    for (final (place, section) in sections.indexed) ...[
      '',
      'Раздел ${place + 1}, ${stamp(section.start)}',
      for (final paragraph in section.paragraphs) '${stamp(paragraph.start)}  ${paragraph.text}',
    ],
    '',
    'Исходное видео: ${video.link}',
    '',
  ].join('\n');

  /// Та же стенограмма файлом: оглавление, разделы и ссылки на место в ролике.
  String markdown({required DateTime at}) {
    String anchor(Section section) => 'section-${section.start.inSeconds}';
    return [
      '# ${_escaped(video.title.isEmpty ? 'Стенограмма' : video.title)}',
      '',
      '> ${_escaped(video.channel.isEmpty ? 'Неизвестный канал' : video.channel)}',
      '',
      '- [Исходное видео](${video.link})',
      '- Язык: $language',
      if (video.duration case final length?) '- Длительность: ${stamp(length)}',
      '- Создано: ${_moment(at)}',
      '',
      '## Оглавление',
      '',
      for (final (place, section) in sections.indexed)
        '- [Раздел ${place + 1}, ${stamp(section.start)}](#${anchor(section)})',
      '',
      '---',
      '',
      for (final (place, section) in sections.indexed) ...[
        '<a id="${anchor(section)}"></a>',
        '## Раздел ${place + 1} · ${stamp(section.start)}',
        '',
        for (final paragraph in section.paragraphs) ...[
          '### [${stamp(paragraph.start)}](${video.link}&t=${paragraph.start.inSeconds}s)',
          '',
          _escaped(paragraph.text),
          '',
        ],
      ],
      '---',
      '',
      '[Открыть исходный ролик](${video.link})',
      '',
    ].join('\n');
  }

  static String _moment(DateTime at) => '${at.toUtc().toIso8601String().split('.').first}Z';

  /// Время с двумя цифрами минут: «00:00».
  static String stamp(Duration time) {
    final text = Wording.clock(time);
    return text.length == 4 ? '0$text' : text;
  }

  static String _escaped(String text) =>
      text.replaceAllMapped(RegExp(r'[\\`*_\[\]<>#|]'), (character) => '\\${character[0]}');
}
