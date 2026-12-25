import 'dart:convert';

import '../core/json.dart';
import '../youtube/innertube.dart';
import 'web_vtt.dart';

/// Кусок панели: до десяти секунд речи.
typedef PanelSegment = ({Duration start, String text});

/// Стенограмма из той же панели, что открывает сайт YouTube кнопкой «Показать текст видео».
/// Прямые адреса субтитров YouTube закрывает целым домашним сетям, отвечая 429 даже на первый
/// запрос дня, а панель отвечает и без входа.
abstract final class TranscriptPanel {
  static const _name = 'PAmodern_transcript_view';

  /// Длинные ролики могут прийти частями; больше этого не бывает даже у стримов.
  static const _longest = 40;

  /// Без этого списка ответ втрое тяжелее.
  static const _fields =
      'content(engagementPanelSectionListRenderer(content(sectionListRenderer(contents('
      'itemSectionRenderer(contents(macroMarkersPanelItemViewModel('
      'item(timelineItemViewModel(contentItems(transcriptSegmentViewModel(simpleText,timestamp)))),'
      'onTap(innertubeCommand(watchEndpoint(startTimeSeconds)))))),continuationItemRenderer)))))';

  /// Пустой список, если у панели нет текста. [language] решает, какую из дорожек ролика пришлют.
  static Future<List<Cue>> load(InnerTube tube, String videoId, String language) async {
    final segments = <PanelSegment>[], seen = <String>{};
    Map<String, Object?>? ask = {'panelId': _name, 'params': params(videoId)};
    for (var page = 0; page < _longest && ask != null; page++) {
      final answer = await tube.panel(ask, language: language, fields: _fields), found = read(answer);
      segments.addAll(found);
      final next = answer.first('continuationItemRenderer').at([
        'continuationEndpoint',
        'continuationCommand',
        'token',
      ]).string;
      ask = next != null && found.isNotEmpty && seen.add(next) ? {'continuation': next} : null;
    }
    return cues(segments);
  }

  /// Поле 149 с номером ролика и вид панели: так параметры собирает сама страница.
  static String params(String videoId) {
    final id = utf8.encode(videoId);
    return base64Encode([0xAA, 0x09, id.length + 4, 0x0A, id.length, ...id, 0x18, 0x02]);
  }

  static List<PanelSegment> read(Json answer) {
    final segments = <PanelSegment>[];
    for (final item in answer.all('macroMarkersPanelItemViewModel')) {
      final segment = item.first('transcriptSegmentViewModel');
      final seconds =
          item.at(['onTap', 'innertubeCommand', 'watchEndpoint', 'startTimeSeconds']).number ??
          _clock(segment['timestamp'].string);
      final text = (segment['simpleText'].string ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
      if (seconds == null || text.isEmpty) continue;
      segments.add((start: Duration(milliseconds: (seconds * 1000).round()), text: text));
    }
    return segments;
  }

  /// «1:02:03» в секундах.
  static double? _clock(String? text) {
    final parts = (text ?? '').split(':').map(double.tryParse).toList();
    return parts.contains(null) ? null : parts.fold<double>(0, (sum, part) => sum * 60 + part!);
  }

  /// Знаков в секунду. Медленнее не говорят, поэтому в долгой тишине прошлая фраза не висит на экране.
  static const _slowest = 9;

  /// Крупнее реплика не поместится в две строки поверх видео.
  static const _widest = 64;

  /// Делит куски на реплики: время между ними по длине текста.
  static List<Cue> cues(List<PanelSegment> segments) {
    final all = [...segments]..sort((a, b) => a.start.compareTo(b.start));
    final cues = <Cue>[];
    for (final (index, segment) in all.indexed) {
      final length = segment.text.length + 1, spoken = (length * 1000 / _slowest).round().clamp(1000, 1 << 31);
      var span = Duration(milliseconds: spoken);
      if (all.elementAtOrNull(index + 1) case final next? when next.start - segment.start < span) {
        span = next.start - segment.start;
      }
      if (span <= Duration.zero) continue;
      var passed = 0;
      for (final text in phrases(segment.text)) {
        final from = segment.start + _part(span, passed, length);
        passed += text.length + 1;
        cues.add(Cue(start: from, end: segment.start + _part(span, passed.clamp(0, length), length), text: text));
      }
    }
    return cues;
  }

  static Duration _part(Duration span, int passed, int length) =>
      Duration(milliseconds: (span.inMilliseconds * passed / length).round());

  /// Режет по знакам препинания, а где их нет, по словам.
  static List<String> phrases(String text) {
    final phrases = <String>[];
    var phrase = '';
    for (final word in text.split(' ')) {
      final isFull = phrase.length + word.length + 1 > _widest;
      final isEnded = phrase.length >= _widest ~/ 2 && RegExp(r'[.!?…,;:]$').hasMatch(phrase);
      if (phrase.isNotEmpty && (isFull || isEnded)) {
        phrases.add(phrase);
        phrase = '';
      }
      phrase = phrase.isEmpty ? word : '$phrase $word';
    }
    return [...phrases, if (phrase.isNotEmpty) phrase];
  }
}
