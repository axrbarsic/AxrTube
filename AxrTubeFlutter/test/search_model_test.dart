import 'dart:io';

import 'package:axrtube/channel/channels.dart';
import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/feed/feeds.dart';
import 'package:axrtube/home/search_model.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('история поиска: повтор берёт новое написание, при наборе видно похожее', () async {
    final folder = Directory.systemTemp.createTempSync('axr');
    addTearDown(() => folder.deleteSync(recursive: true));
    final tube = InnerTube(MockClient((_) async => http.Response('{}', 200)));
    final model = SearchModel(Feeds(tube), Channels(tube), SavedMap(File('${folder.path}/memory.json')));
    addTearDown(model.dispose);
    await model.search('Джаз');
    await model.search('космос');
    await model.search(' джаз ');
    model.typed('');
    expect(model.recent, ['джаз', 'космос']);
    model.typed('КОС');
    expect(model.recent, ['космос']);
    await model.search('  ');
    model.typed('');
    expect(model.recent, hasLength(2));
  });
}
