import '../feed/video.dart';
import '../feed/wording.dart';
import 'web_vtt.dart';

typedef Paragraph = ({Duration start, String text});

/// Раздел стенограммы: пять минут ролика.
typedef Section = ({Duration start, List<Paragraph> paragraphs});

/// Стенограмма, собранная из реплик в разделы и абзацы: её читают и копируют целиком.
class TranscriptBook {
  const TranscriptBook(this.video, this.sections);

  factory TranscriptBook.of(Video video, List<Cue> cues) {
    final sections = <Section>[];
    for (final paragraph in _paragraphs(cues)) {
      final part = paragraph.start.inSeconds ~/ _sectionSeconds;
      if (sections.isEmpty || sections.last.start.inSeconds ~/ _sectionSeconds != part) {
        sections.add((start: paragraph.start, paragraphs: [paragraph]));
      } else {
        sections.last.paragraphs.add(paragraph);
      }
    }
    return TranscriptBook(video, sections);
  }

  static const _sectionSeconds = 300;

  /// Абзац заканчивается на точке, если уже набрал слова; длиннее предела не бывает.
  static const _fewest = 35, _most = 110;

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
        final isBreak =
            words >= _fewest &&
            RegExp(r'[.!?…]["»)]?$').hasMatch(last.text.trim()) &&
            (cue.start - first).inSeconds >= 20;
        final isOther = first.inSeconds ~/ _sectionSeconds != cue.start.inSeconds ~/ _sectionSeconds;
        if (isBreak || isOther || words + count > _most || (cue.start - last.end).inSeconds > 4) flush();
      }
      group.add(cue);
      words += count;
    }
    flush();
    return result;
  }

  /// Весь текст для буфера обмена.
  String get text => [
    video.title.isEmpty ? 'Стенограмма' : video.title,
    if (video.channel.isNotEmpty) video.channel,
    '${video.link}',
    for (final (place, section) in sections.indexed) ...[
      '',
      'Раздел ${place + 1}, ${Wording.clock(section.start)}',
      for (final paragraph in section.paragraphs) '${Wording.clock(paragraph.start)}  ${paragraph.text}',
    ],
    '',
  ].join('\n');

  /// Та же стенограмма файлом: оглавление, разделы и ссылки на место в ролике.
  String markdown({required DateTime at, String? language}) {
    String anchor(Section section) => 'section-${section.start.inSeconds}';
    return [
      '# ${_escaped(video.title.isEmpty ? 'Стенограмма' : video.title)}',
      '',
      '> ${_escaped(video.channel.isEmpty ? 'Неизвестный канал' : video.channel)}',
      '',
      '- [Исходное видео](${video.link})',
      if (language != null) '- Язык: ${_language(language)}',
      if (video.duration case final length?) '- Длительность: ${_stamp(length)}',
      '- Создано: ${at.toUtc().toIso8601String().split('.').first}Z',
      '',
      '## Оглавление',
      '',
      for (final (place, section) in sections.indexed)
        '- [Раздел ${place + 1}, ${_stamp(section.start)}](#${anchor(section)})',
      '',
      '---',
      '',
      for (final (place, section) in sections.indexed) ...[
        '<a id="${anchor(section)}"></a>',
        '## Раздел ${place + 1} · ${_stamp(section.start)}',
        '',
        for (final paragraph in section.paragraphs) ...[
          '### [${_stamp(paragraph.start)}](${video.link}&t=${paragraph.start.inSeconds}s)',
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

  static String _language(String code) => switch (code.split('-').first) {
    'ru' => 'Русский',
    'en' => 'English',
    _ => code,
  };

  static String _stamp(Duration time) {
    final text = Wording.clock(time);
    return text.length == 4 ? '0$text' : text;
  }

  static String _escaped(String text) =>
      text.replaceAllMapped(RegExp(r'[\\`*_\[\]<>#|]'), (character) => '\\${character[0]}');
}
