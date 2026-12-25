import 'dart:io';

import 'package:axrtube/core/json.dart';
import 'package:axrtube/journal/journal.dart';
import 'package:axrtube/journal/journal_record.dart';
import 'package:axrtube/journal/metered_client.dart';
import 'package:axrtube/player/traffic.dart';
import 'package:axrtube/watch/end_cards.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

void main() {
  late Directory folder;
  var now = DateTime(2026, 12, 24, 10);

  setUp(() => (folder, now) = (temporaryFolder(), DateTime(2026, 12, 24, 10)));
  tearDown(() => folder.existsSync() ? folder.deleteSync(recursive: true) : null);

  test('журнал: повторы складываются, после сбоя строки не слипаются, старые дни уходят', () {
    File('${folder.path}/2026-12-01.jsonl').writeAsStringSync('');
    File('${folder.path}/2026-12-24.jsonl').writeAsStringSync('{"at":"2026-12-24T07:00');
    final journal = Journal(folder, now: () => now);
    for (var time = 0; time < 3; time++) {
      journal.add(JournalLevel.error, 'Player', 'не играет');
    }
    journal
      ..add(JournalLevel.notice, 'App', 'на экране')
      ..add(JournalLevel.mark, 'User', 'заикается');
    final problems = journal.problems();
    expect(problems.map((record) => (record.text, record.times)), [
      ('заикается', null),
      ('не играет', 2),
      ('не играет', null),
    ]);
    expect(journal.files.map((file) => file.uri.pathSegments.last), ['2026-12-24.jsonl']);
    journal.clear();
    expect(journal.files, isEmpty);
    journal.add(JournalLevel.error, 'Player', 'снова');
    expect(journal.problems().single.text, 'снова');
  });

  test('под конец дневного запаса место остаётся только ошибкам', () {
    final journal = Journal(folder, dayBytes: 400, now: () => now);
    for (var index = 0; index < 10; index++) {
      journal.add(JournalLevel.notice, 'App', 'мелочь номер $index');
    }
    journal.add(JournalLevel.error, 'App', 'беда');
    expect(journal.problems().single.text, 'беда');
    expect(journal.files.single.lengthSync(), lessThanOrEqualTo(400));
  });

  test('журнал для отправки: дни по порядку, лишнее начало отрезано, в кратком есть то, что было перед ошибкой', () {
    final journal = Journal(folder, now: () => now);
    for (var index = 0; index < 9; index++) {
      journal.add(JournalLevel.notice, 'App', 'шаг $index');
    }
    journal.add(JournalLevel.error, 'App', 'беда');
    now = DateTime(2026, 12, 25, 10);
    journal.add(JournalLevel.notice, 'App', 'назавтра');
    Iterable<String> texts(String text) => JournalRecord.readAll(text).map((record) => record.text);
    expect(texts(journal.text()), [for (var index = 0; index < 9; index++) 'шаг $index', 'беда', 'назавтра']);
    expect(texts(journal.text(limit: 200)).last, 'назавтра');
    expect(texts(journal.digest()), ['шаг 4', 'шаг 5', 'шаг 6', 'шаг 7', 'шаг 8', 'беда']);
    expect(texts(journal.bundle().readAsStringSync()), hasLength(11));
    expect(journal.files, hasLength(2));
  });

  test('ключи, адреса и почта в журнал не попадают', () {
    final text = JournalScrubber.clean(
      'https://r1.googlevideo.com/videoplayback?sig=abc Bearer ya29.secretsecret me@mail.test refresh_token: 1//abcdefghij',
    );
    expect(text, 'https://r1.googlevideo.com/… Bearer <ключ> <почта> refresh_token: <ключ>');
  });

  test('сеть: байты считаются, отказы пишутся, отсутствие вставок не ошибка', () async {
    var bytes = 0;
    final client = MeteredClient(MockClient((_) async => http.Response('12345', 200)))
      ..onBytes = (count) => bytes += count;
    await client.get(Uri.parse('https://www.youtube.com/a'));
    expect(bytes, 5);
    expect(MeteredClient.verdict('googlevideo.com', code: 403, spent: Duration.zero), 'googlevideo.com: ответ 403');
    expect(MeteredClient.verdict('ajay.app', code: 404, spent: Duration.zero), null);
    expect(
      MeteredClient.verdict('youtube.com', code: 200, spent: const Duration(seconds: 12)),
      'youtube.com: ответ через 12 с',
    );
  });

  test('расход ролика складывается из звука и остальных запросов, прошлый ролик не мешает', () {
    final traffic = Traffic()
      ..record(1000, now)
      ..add(200, now);
    expect(traffic.total, 1200);
    traffic
      ..restart()
      ..record(1500, now, isCurrent: false)
      ..add(50, now)
      ..record(300, now)
      ..record(400, now);
    expect(traffic.total, 450);
  });

  test('заставки: берутся только ролики и только в своё время', () {
    Map<String, Object?> card(String style, Object? endpoint) => {
      'endscreenElementRenderer': {
        'style': style,
        'endpoint': endpoint,
        'title': {'simpleText': 'Дальше'},
        'left': 10,
        'startMs': '5000',
        'endMs': '9000',
      },
    };
    final cards = EndCard.readAll(
      Json({
        'endscreen': {
          'endscreenRenderer': {
            'elements': [
              card('VIDEO', {
                'watchEndpoint': {'videoId': 'b'},
              }),
              card('CHANNEL', {'browseEndpoint': <String, Object?>{}}),
            ],
          },
        },
      }),
    );
    expect((cards.single.videoId, cards.single.title, cards.single.left), ('b', 'Дальше', 10));
    expect(
      [
        for (final second in [4, 5, 9, 10]) cards.single.isVisibleAt(Duration(seconds: second)),
      ],
      [false, true, true, false],
    );
  });
}
