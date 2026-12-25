import 'dart:convert';
import 'dart:io';

import 'package:axrtube/account/profile.dart';
import 'package:axrtube/app/version.dart';
import 'package:axrtube/channel/channel.dart';
import 'package:axrtube/core/json.dart';
import 'package:axrtube/feed/search_filter.dart';
import 'package:axrtube/rss/rss_reader.dart';
import 'package:axrtube/transcript/spoken_transcript.dart';
import 'package:axrtube/transcript/transcript_book.dart';
import 'package:axrtube/transcript/web_vtt.dart';
import 'package:axrtube/watch/comments.dart';
import 'package:axrtube/watch/linked_text.dart';
import 'package:axrtube/watch/watch_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

Json json(Object value) => Json(jsonDecode(jsonEncode(value)));

void main() {
  test('страница ролика: канал, главы без повторов, похожие без самого ролика', () {
    Map<String, Object> chapter(String title, int start) => {
      'macroMarkersListItemRenderer': {
        'title': {'simpleText': title},
        'onTap': {
          'watchEndpoint': {'startTimeSeconds': start},
        },
      },
    };
    final page = WatchPage.read(
      json({
        'contents': {
          'twoColumnWatchNextResults': {
            'results': {
              'videoOwnerRenderer': {
                'title': {'simpleText': 'Канал'},
                'subscriberCountText': {'simpleText': '1,2 млн подписчиков'},
                'navigationEndpoint': {
                  'browseEndpoint': {'browseId': 'UC1'},
                },
              },
            },
            'secondaryResults': [
              for (final id in ['a', 'b'])
                {
                  'videoRenderer': {'videoId': id},
                },
            ],
          },
        },
        'panels': [chapter('Вторая', 60), chapter('Первая', 0), chapter('Вторая', 60)],
      }),
      'a',
    );
    expect((page.channel, page.channelId, page.shortSubscribers), ('Канал', 'UC1', '1,2 млн'));
    expect(page.chapters.map((chapter) => chapter.title), ['Первая', 'Вторая']);
    expect(page.related.map((video) => video.id), ['b']);
  });

  test('комментарии: порядок показа приходит со страницей ролика, ответы не смешиваются', () {
    Map<String, Object> order(String title) => {
      'title': title,
      'serviceEndpoint': {
        'continuationCommand': {'token': 'код $title'},
      },
    };
    final orders = CommentsPage.ordersOn(
      json({
        'engagementPanels': [
          {
            'sortFilterSubMenuRenderer': {
              'subMenuItems': [order('популярные'), order('новые')],
            },
          },
        ],
      }),
    );
    expect(orders.map((order) => order.token), ['код популярные', 'код новые']);
    expect(CommentsPage.read(json(const {}), known: orders).orders, orders);
  });

  test('номер версии в приложении и в сборке один', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('\nversion: $appVersion+'));
  });

  test('метки времени и ссылки в описании', () {
    final pieces = LinkedText.split('Начало 1:05, сайт https://axr.test/a. Счёт 12:345');
    expect(pieces.map((piece) => piece.text), ['Начало ', '1:05', ', сайт ', 'https://axr.test/a', '. Счёт 12:345']);
    expect((pieces[1].time, pieces[3].link?.host), (const Duration(seconds: 65), 'axr.test'));
  });

  test('фильтр поиска: без выбора кода нет, с выбором он постоянный', () {
    expect(const SearchFilter().code, isNull);
    expect(const SearchFilter(length: SearchLength.long).code, isNotEmpty);
  });

  test('имя аккаунта берётся у выбранного', () {
    Map<String, Object> item(String name, {required bool isSelected}) => {
      'accountItem': {
        'isSelected': isSelected,
        'accountName': {'simpleText': name},
      },
    };
    final found = Profile.read(json([item('Первый', isSelected: false), item('Второй', isSelected: true)]));
    expect(found?.$1, 'Второй');
    expect(Profile.read(json(const [])), isNull);
  });

  test('шапка подписки: оценка читается из нового ответа', () {
    expect(Relation.read(json({'likeStatus': 'DISLIKE'})).rating, Rating.dislike);
  });

  test('фразы бегущей стенограммы: точка и длина делят, слова получают время', () {
    const cue = Cue(
      start: Duration(seconds: 1),
      end: Duration(seconds: 5),
      text: 'Это довольно длинное предложение. А это уже второе',
    );
    final lines = SpokenTranscript.lines(const [cue]);
    expect(lines.map((line) => line.words.length), [4, 4]);
    expect((lines.first.start, lines.last.start > lines.first.start), (const Duration(seconds: 1), true));
    expect(SpokenTranscript.lineAt(lines, Duration.zero), -1);
    expect(SpokenTranscript.lineAt(lines, const Duration(minutes: 1)), 1);
    expect(lines.first.wordAt(const Duration(seconds: 1)), 0);
  });

  test('стенограмма: разделы по пять минут, молчание начинает абзац', () {
    Cue cue(int start, String text) => Cue(
      start: Duration(seconds: start),
      end: Duration(seconds: start + 2),
      text: text,
    );
    final book = TranscriptBook.of(video('a'), [cue(0, 'Раз'), cue(2, 'два'), cue(20, 'три'), cue(301, 'четыре')]);
    expect(book.sections.map((section) => section.paragraphs.length), [2, 1]);
    expect(book.sections.first.paragraphs.first.text, 'Раз два');
    expect(book.text(at: DateTime.utc(2026)), contains('Язык: Русский\nДлительность: 10:00\n'));
    expect(book.text(at: DateTime.utc(2026)), contains('Раздел 2, 05:01'));
    // Повтор конца прошлой реплики уходит; фраза в 40 слов рвётся только через 45 секунд.
    expect(
      TranscriptBook.of(video('a'), [cue(0, 'раз два'), cue(2, 'Два, три')]).sections.single.paragraphs.single.text,
      'раз два три',
    );
    final phrase = [for (var word = 0; word < 40; word++) 'с$word'].join(' ');
    List<String> split(int next) => [
      for (final part in TranscriptBook.of(video('a'), [
        Cue(
          start: Duration.zero,
          end: Duration(seconds: next),
          text: '$phrase.',
        ),
        cue(next, 'дальше'),
      ]).sections.single.paragraphs)
        part.text,
    ];
    expect((split(30).length, split(46).length), (1, 2));
  });

  test('RSS: номер канала из ссылки и ролики с датой', () {
    const id = 'UCaaaaaaaaaaaaaaaaaaaaaa';
    expect(RssReader.channelOf('youtube.com/channel/$id/videos'), id);
    expect(RssReader.channelOf('https://www.youtube.com/feeds/videos.xml?channel_id=$id'), id);
    expect(RssReader.channelOf('https://youtube.com.evil.test/channel/$id'), isNull);
    const xml =
        '<feed><title>Лента</title><author><name>Канал &amp; Ко</name></author>'
        '<entry><yt:videoId>v1</yt:videoId><title>Ролик</title><published>2026-12-20T10:00:00+00:00</published>'
        '<media:community><media:statistics views="15"/></media:community></entry></feed>';
    final (title, videos) = RssReader.read(xml, id, DateTime.utc(2026, 12, 23, 12));
    final found = videos.single.video;
    expect((title, found.id, found.views, found.published), ('Канал & Ко', 'v1', 15, '3 дня назад'));
  });
}
