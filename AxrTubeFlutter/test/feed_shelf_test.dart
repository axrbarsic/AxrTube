import 'dart:async';
import 'dart:io';

import 'package:axrtube/feed/feed_shelf.dart';
import 'package:axrtube/feed/paged_feed.dart';
import 'package:axrtube/feed/video.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late Directory folder;
  late FeedShelf shelf;
  var isSignedIn = false;
  setUp(() {
    folder = temporaryFolder();
    isSignedIn = false;
    shelf = FeedShelf(Directory('${folder.path}/feeds'), isSignedIn: () => isSignedIn);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  PagedFeed feed(Future<VideoPage> Function() load, {bool onlyOffline = false}) =>
      PagedFeed(({after}) => load(), shelf: shelf, name: () => 'home', onlyOffline: onlyOffline);
  List<String> ids(PagedFeed feed) => [for (final video in feed.videos) video.id];

  test('прошлая лента видна сразу, без сети остаётся на экране', () async {
    await feed(() async => VideoPage([video('a'), video('b')])).refresh();
    final answer = Completer<VideoPage>(), next = feed(() => answer.future), loading = next.refresh();
    expect(ids(next), ['a', 'b']);
    expect(next.showsSaved, isTrue);
    answer.completeError(const SocketException('нет сети'));
    await loading;
    expect(ids(next), ['a', 'b']);
    expect(next.problem, isNotNull);
  });

  test('пока листают, свежая лента ждёт возврата наверх', () async {
    await feed(() async => VideoPage([video('a')])).refresh();
    final next = feed(() async => VideoPage([video('c')]))..isBrowsing = true;
    await next.refresh();
    expect(ids(next), ['a']);
    expect(next.isLoading, isFalse);
    next.isBrowsing = false;
    expect(ids(next), ['c']);
    expect((next.showsSaved, next.replaced), (false, 1));
  });

  test('Shorts берут прошлую ленту, только когда новой нет', () async {
    await feed(() async => VideoPage([video('a')])).refresh();
    final answer = Completer<VideoPage>(), next = feed(() => answer.future, onlyOffline: true);
    final loading = next.refresh();
    expect(next.videos, isEmpty);
    answer.completeError(const SocketException('нет сети'));
    await loading;
    expect(ids(next), ['a']);
  });

  test('чужая лента не видна, опоздавшая запись отбрасывается', () {
    final epoch = shelf.epoch;
    shelf.save('home', [video('a')], epoch: epoch);
    isSignedIn = true;
    expect(shelf.videos('home'), isEmpty);
    shelf
      ..forgetEverything()
      ..save('home', [video('a')], epoch: epoch);
    isSignedIn = false;
    expect(shelf.videos('home'), isEmpty);
  });

  test('карточка плейлиста переживает запись, эфир не хранится', () {
    final list = Video(id: 'p', title: 'П', isPlaylist: true, picture: Uri.parse('https://i.test/p'), progress: 0.5);
    shelf.save('home', [list, const Video(id: 'live', title: 'Э', isLive: true)], epoch: shelf.epoch);
    final found = shelf.videos('home').single;
    expect((found.isPlaylist, found.picture, found.progress), (true, list.picture, 0.5));
  });

  test('«Не интересует» убирает ролик из всех открытых лент', () async {
    Future<VideoPage> load({String? after}) async =>
        const VideoPage([Video(id: 'a', title: ''), Video(id: 'b', title: '')]);
    final feeds = [PagedFeed(load), PagedFeed(load)];
    for (final feed in feeds) {
      await feed.refresh();
    }
    PagedFeed.hide('a');
    expect([for (final feed in feeds) feed.videos.map((video) => video.id).join()], ['b', 'b']);
    for (final feed in feeds) {
      feed.dispose();
    }
  });
}
