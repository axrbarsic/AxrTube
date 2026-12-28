import 'package:axrtube/iphone/iphone_films.dart';
import 'package:axrtube/iphone/iphone_link.dart';
import 'package:axrtube/torrents/torrent.dart';
import 'package:axrtube/torrents/torrents.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class OneTorrent extends Torrents {
  final torrent = Torrent('a', 'Сериал', const [
    (index: 0, name: 'S01E01.mkv', folder: '', size: 100),
    (index: 1, name: 'S01E02.mkv', folder: '', size: 300),
  ]);

  @override
  List<Torrent> get all => [torrent];
  void tell() => notifyListeners();
  @override
  Future<void> start() async {}
  @override
  Future<Torrent> add(List<int> what) async => torrent;
  @override
  Future<void> choose(Torrent torrent, Set<int> files) async {}
  @override
  Future<void> resume(Torrent torrent) async {}
  @override
  Future<void> pause(Torrent torrent) async {}
  @override
  Future<void> remove(Torrent torrent, {required bool withFiles}) async {}
}

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('axrtube/iphone');

  test('пока серии качаются, экран горит и iOS видит, сколько осталось; потом закачка отпускает только своё', () async {
    final asked = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final torrents = OneTorrent();
    LongWork(torrents, const IphoneLink());

    torrents.torrent
      ..isLive = true
      ..wanted = {0, 1}
      ..done = [50, 50];
    torrents.tell();
    await pumpEventQueue();
    expect(asked.first.arguments, {'why': 'load', 'on': true});
    expect((asked.last.arguments as Map)['part'], 0.25);

    torrents.torrent.done = [100, 300];
    asked.clear();
    torrents.tell();
    await pumpEventQueue();
    expect([for (final call in asked) call.method], ['hold', 'rest']);
    expect(asked.first.arguments, {'why': 'load', 'on': false});

    asked.clear();
    torrents.tell();
    expect(asked, isEmpty);
  });
}
