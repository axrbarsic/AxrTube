import 'package:axrtube/transcript/web_vtt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('обычные субтитры: разметка и знаки', () {
    final cues = WebVtt.read(
      'WEBVTT\n\n00:01.000 --> 00:02.500\n<b>Том</b> &amp; Джерри&#39;с\n\n00:03.000 --> 00:04.000\nДа',
    );
    expect(cues.map((cue) => cue.text), ["Том & Джерри'с", 'Да']);
    expect(cues.first.end, const Duration(milliseconds: 2500));
  });

  test('бегущие субтитры не повторяются, у слов есть время', () {
    const text =
        'WEBVTT\n\n'
        '00:00:01.000 --> 00:00:03.000 align:start\n \nпривет<00:00:01.500><c> мой</c><00:00:02.000><c> друг</c>\n\n'
        '00:00:03.000 --> 00:00:03.010\nпривет мой друг\n \n\n'
        '00:00:03.010 --> 00:00:05.000\nпривет мой друг\nкак<00:00:03.500><c> дела</c>\n';
    final cues = WebVtt.read(text);
    expect(cues.map((cue) => cue.text), ['привет мой', 'друг', 'как дела']);
    expect(cues.first.wordStarts!.map((time) => time.inMilliseconds), [1000, 1500]);
    // Фраза появляется незадолго до последнего слова и держится до следующей.
    expect(cues.first.shownAt, const Duration(milliseconds: 1300));
    expect(cues.first.end, cues[1].shownAt);
  });

  test('мусор не роняет разбор', () {
    expect(WebVtt.read(''), isEmpty);
    expect(WebVtt.read('00:xx --> 1\nтекст\n&#99999999999;'), isEmpty);
  });
}
