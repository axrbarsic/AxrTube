import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const titles = [
  'Как устроен синтезатор: от генератора до фильтра',
  'Ночной джаз для работы',
  'Большой разговор о космосе с астрофизиком',
  'Почему море солёное',
  'История одного моста',
  'Как варят сыр в горах',
];

/// YouTube на столе: отвечает карточками, плеером и субтитрами.
final fakeTube = MockClient((request) async {
  http.Response json(Object body) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
  Object card(int index) => {
    'videoRenderer': {
      'videoId': 'video00000$index',
      'title': {'simpleText': titles[index]},
      'ownerText': {
        'runs': [
          {
            'text': 'Канал ${index + 1}',
            'navigationEndpoint': {
              'browseEndpoint': {'browseId': 'UC$index'},
            },
          },
        ],
      },
      'lengthText': {'simpleText': '${index + 9}:0$index'},
      'viewCountText': {'simpleText': '${index + 1}2 345 просмотров'},
      'publishedTimeText': {'simpleText': '${index + 5} дней назад'},
    },
  };
  switch (request.url.path) {
    case '/youtubei/v1/browse' || '/youtubei/v1/search':
      return json({
        'header': {
          'c4TabbedHeaderRenderer': {
            'title': 'Канал 2',
            'subscriberCountText': {'simpleText': '1,2 млн подписчиков'},
          },
        },
        'contents': [for (var index = 0; index < titles.length; index++) card(index)],
      });
    case '/youtubei/v1/next':
      return json({
        'contents': {
          'twoColumnWatchNextResults': {
            'results': {
              'videoOwnerRenderer': {
                'title': {'simpleText': 'Канал 2'},
                'subscriberCountText': {'simpleText': '1,2 млн подписчиков'},
                'navigationEndpoint': {
                  'browseEndpoint': {'browseId': 'UC1'},
                },
              },
              'videoSecondaryInfoRenderer': {
                'attributedDescription': {'content': 'Музыка для работы ночью. Начало в 0:15, сайт https://axr.test'},
              },
            },
            'secondaryResults': [for (var index = 0; index < titles.length; index++) card(index)],
          },
        },
      });
    case '/youtubei/v1/player':
      final id = jsonDecode(request.body)['videoId'];
      return json({
        'playabilityStatus': {'status': 'OK'},
        'videoDetails': {'videoId': id, 'title': titles[1], 'author': 'Канал 2', 'lengthSeconds': '600'},
        'streamingData': {
          'formats': [
            {
              'itag': 18,
              'mimeType': 'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
              'url': 'https://media.test/v?clen=9',
            },
          ],
          'adaptiveFormats': [
            {'itag': 140, 'mimeType': 'audio/mp4', 'bitrate': 1, 'url': 'https://media.test/a?mime=audio/mp4&clen=9'},
          ],
        },
        'captions': {
          'playerCaptionsTracklistRenderer': {
            'captionTracks': [
              {'baseUrl': 'https://www.youtube.com/captions', 'languageCode': 'ru'},
            ],
          },
        },
      });
    case '/captions':
      String time(int second) => '00:${'${second ~/ 60}'.padLeft(2, '0')}:${'${second % 60}'.padLeft(2, '0')}.000';
      return http.Response.bytes(
        utf8.encode(
          'WEBVTT\n\n${[for (var line = 0; line < 60; line++) '${time(line * 4)} --> ${time(line * 4 + 4)}\nРеплика номер $line о том, как звучит ночь'].join('\n\n')}',
        ),
        200,
      );
    case '/complete/search':
      return http.Response.bytes(utf8.encode('f(["дж",[["джаз"],["джазовая гитара"]]])'), 200);
  }
  return http.Response('', 206);
});
