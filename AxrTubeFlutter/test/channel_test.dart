import 'dart:convert';

import 'package:axrtube/channel/channel.dart';
import 'package:axrtube/channel/channels.dart';
import 'package:axrtube/channel/relation_model.dart';
import 'package:axrtube/core/json.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _relation =
    '{"b":{"segmentedLikeDislikeButtonRenderer":{"likeButton":{"toggleButtonRenderer":{"isToggled":true}}}}}';

void main() {
  test('шапка канала: прежняя и новая', () {
    final old = Channel.read(
      Json(jsonDecode('{"header":{"c4TabbedHeaderRenderer":{"title":"А","subscriberCountText":{"simpleText":"5"}}}}')),
      'UC1',
    );
    expect((old.id, old.title, old.about), ('UC1', 'А', '5'));
    final fresh = Channel.read(
      Json(
        jsonDecode(
          '{"metadata":{"channelMetadataRenderer":{"externalId":"UC2"}},"header":{"pageHeaderRenderer":{"pageTitle":"Б",'
          '"content":{"pageHeaderViewModel":{"metadata":{"contentMetadataViewModel":{"metadataRows":'
          '[{"metadataParts":[{"text":{"content":"@b"}}]},{"metadataParts":[{"text":{"content":"7 млн"}},{"text":{"content":"90 видео"}}]}]}}}}}}}',
        ),
      ),
      '@b',
    );
    expect((fresh.id, fresh.title, fresh.about), ('UC2', 'Б', '7 млн • 90 видео'));
  });

  test('подписка: один короткий вопрос, совместный ролик не путает каналы', () async {
    var body = '{"c":[{"subscribeButtonRenderer":{"channelId":"UC1","subscribed":true}}]}';
    late Uri asked;
    final channels = Channels(
      InnerTube(
        MockClient((request) async {
          asked = request.url;
          return http.Response(body, 200);
        }),
        token: () async => 'мой',
      ),
    );
    expect(await channels.subscription('v'), (channelId: 'UC1', isOn: true));
    expect(asked.queryParameters['fields'], contains('subscribeButtonRenderer(subscribed,channelId)'));
    body = '{"c":[{"subscribeButtonRenderer":{"channelId":"UC2","subscribed":false}}]}';
    expect(await channels.subscription('v'), (channelId: 'UC2', isOn: false));
    body = '{}';
    expect(await channels.subscription('v'), null);
  });

  test('подписки: меню пустое — каналы берутся из ленты', () async {
    String tile(String id, String owner, {String type = 'VIDEO'}) =>
        '{"tileRenderer":{"contentType":"TILE_CONTENT_TYPE_$type","onSelectCommand":{"watchEndpoint":{"videoId":"v"}},'
        '"onLongPressCommand":{"showMenuCommand":{"subtitle":{"simpleText":"$owner • $id"}}},'
        '"metadata":{"tileMetadataRenderer":{"lines":[{"lineRenderer":{"items":[{"lineItemRenderer":'
        '{"text":{"runs":[{"text":"$owner"}]}}}]}}]}}}}';
    var guide =
        '{"items":[{"guideEntryRenderer":{"navigationEndpoint":{"browseEndpoint":{"browseId":"FEtrending"}}}}]}';
    final asked = <String>[];
    final channels = Channels(
      InnerTube(
        MockClient((request) async {
          final endpoint = request.url.path.split('/v1/').last;
          asked.add(endpoint);
          final body = endpoint == 'guide'
              ? guide
              : '[${tile('@b', 'Б')},${tile('@a', 'А')},${tile('@b', 'Б')},${tile('нет', 'В')},${tile('@g', 'Г', type: 'CHANNEL')}]';
          return http.Response.bytes(utf8.encode(endpoint == 'guide' ? body : '{"c":$body}'), 200);
        }),
        token: () async => 'мой',
      ),
    );
    expect([for (final channel in await channels.followed()) '${channel.id} ${channel.title}'], ['@a А', '@b Б']);
    expect(asked, ['guide', 'browse']);
    guide =
        '{"items":[{"guideEntryRenderer":{"formattedTitle":{"simpleText":"М"},"navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}}}]}';
    asked.clear();
    expect((await channels.followed()).single.id, 'UC1');
    expect(asked, ['guide']);
  });

  test('оценка: запрос с ключом, при отказе кнопка возвращается', () async {
    final sent = <String>[];
    var status = 200;
    final client = MockClient((request) async {
      final endpoint = request.url.path.split('/v1/').last;
      expect(request.headers['Authorization'], 'Bearer мой');
      if (endpoint == 'next') return http.Response(_relation, 200);
      sent.add(endpoint);
      return http.Response('{}', status);
    });
    final model = RelationModel(Channels(InnerTube(client, token: () async => 'мой')));
    await model.show('v');
    expect(model.relation!.rating, Rating.like);
    await model.rate(Rating.dislike);
    expect(model.relation!.rating, Rating.dislike);
    status = 403;
    await model.rate(Rating.dislike);
    expect((model.relation!.rating, model.problem != null), (Rating.dislike, true));
    expect(sent, ['like/dislike', 'like/removelike']);
  });
}
