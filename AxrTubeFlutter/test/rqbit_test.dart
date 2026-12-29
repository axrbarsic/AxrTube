import 'dart:convert';
import 'dart:io';

import 'package:axrtube/torrents/rqbit.dart';
import 'package:axrtube/torrents/rqbit_host.dart';
import 'package:axrtube/torrents/torrent_road.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:flutter_test/flutter_test.dart';

const id = '08ada5a7a6183aae1e09d831df6748d566095a10';

/// Движок на бумаге: отвечает теми же словами, что и настоящий.
class PaperHost extends RqbitHost {
  PaperHost({this.isPhone = true});

  @override
  final bool isPhone;
  @override
  bool hasWork = true;
  HttpServer? server;
  int starts = 0, stops = 0;
  final ports = <int>{};
  final nets = <String>[];
  final asked = <String>[];
  String state = 'live';

  /// Столько раз движок ответит, что ещё сверяет новую раздачу с диском.
  int checks = 0;
  bool isDone = false, isKnown = true, isWatched = false;
  List<int> done = [40, 0];

  @override
  Future<void> start(int port, String pass, String net) async {
    starts++;
    nets.add(net);
    ports.add(port);
    await server?.close(force: true);
    final mine = server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    mine.listen((request) async {
      final path = request.uri.path, body = await utf8.decodeStream(request);
      if (request.method == 'POST') asked.add('${path.split('/').last} $body'.trim());
      if (path.endsWith('/pause')) state = 'paused';
      if (path.endsWith('/start')) state = 'live';
      final details = {
        'info_hash': id,
        'name': 'Сериал',
        'files': [
          for (var number = 1; number < 3; number++)
            {
              'name': 'S01E0$number.mkv',
              'components': ['Сезон 1', 'S01E0$number.mkv'],
              'length': 100,
              'included': number == 1,
            },
        ],
      };
      final answer = path == '/torrents' && request.method == 'GET'
          ? {
              'torrents': [
                if (isKnown) {'id': 0, 'info_hash': id},
              ],
            }
          : path == '/torrents'
          ? {'id': 0, 'details': details}
          : path.endsWith('/stats/v1')
          ? {
              'state': checks-- > 0 ? 'initializing' : state,
              'finished': isDone,
              'watched': isWatched,
              'file_progress': done,
            }
          : path == '/torrents/$id'
          ? details
          : <String, Object?>{};
      if (path.endsWith('/update_only_files') && checks > 0) request.response.statusCode = 500;
      request.response.write(jsonEncode(answer));
      await request.response.close();
    });
  }

  @override
  void stop() {
    stops++;
    server?.close(force: true);
  }
}

void main() {
  late PaperHost host;
  late Rqbit engine;
  var hasWifi = true, isOpen = false, needsVpn = false;
  String? vpn;
  var now = DateTime(2026, 12, 27);

  Rqbit make() {
    Future<TorrentRoad> find() =>
        TorrentRoad.find(needsVpn: needsVpn, tunnel: () async => vpn, mayLoad: () async => hasWifi);
    final made = Rqbit(host, find: find, now: () => now, isOpen: () => isOpen);
    addTearDown(made.dispose);
    return made;
  }

  setUp(() {
    host = PaperHost();
    hasWifi = true;
    isOpen = needsVpn = false;
    vpn = null;
    engine = make();
  });

  test('без раздач движок на телефоне не поднимается, пока не понадобится', () async {
    host.hasWork = false;
    await engine.start();
    expect(host.starts, 0);
    await engine.wake();
    expect(host.starts, 1);
  });

  test('новая раздача ничего не качает, пока не выбрали серию', () async {
    host.isKnown = false;
    final torrent = await engine.add(utf8.encode('magnet:?xt=urn:btih:$id'));
    expect(host.asked.last, 'update_only_files {"only_files":[]}');
    expect(torrent.wanted, isEmpty);
    expect(torrent.films.first.folder, 'Сезон 1');
  });

  test('пока движок сверяет раздачу с диском, выбор серий ждёт', () async {
    host
      ..isKnown = false
      ..checks = 2;
    await engine.add([1]);
    expect(host.asked.where((one) => one.startsWith('update')), hasLength(1));
  });

  test('докачанное прежде не считается просмотренным и не стирается', () async {
    host
      ..isKnown = false
      ..done = [100, 30];
    final torrent = await engine.add([1]);
    expect(host.asked.last, 'update_only_files {"only_files":[0]}');
    expect(torrent.wanted, {0});
  });

  test('пока серию смотрят, раздача живёт, хотя качать ничего не велено', () async {
    host
      ..isDone = true
      ..isWatched = true;
    await engine.start();
    await engine.tick();
    expect(host.state, 'live');
    host.isWatched = false;
    await engine.tick();
    expect(host.state, 'paused');
    await engine.resume(engine.all.single);
    await engine.tick();
    expect(host.state, 'live', reason: 'плеер ещё не успел прийти');
    now = now.add(const Duration(seconds: 30));
    await engine.refresh();
    expect(host.state, 'paused');
  });

  test('после сна движок поднимается на том же порту', () async {
    await engine.start();
    await engine.tick();
    expect(host.starts, 1);
    now = now.add(const Duration(minutes: 5));
    await engine.tick();
    expect((host.starts, host.ports.length), (2, 1));
    expect(engine.all.single.wanted, {0});
  });

  test('без дела движок закрывается, а список раздач остаётся', () async {
    host.isDone = true;
    await engine.start();
    await engine.tick();
    expect(host.stops, 0, reason: 'только что понадобился');
    // Каждая секунда на счету: телефон уснул раньше, чем движок успел закрыться.
    now = now.add(const Duration(minutes: 5));
    await engine.tick();
    expect((host.starts, host.stops, engine.all.length), (1, 1, 1));
    now = now.add(const Duration(hours: 1));
    await engine.tick();
    expect(host.starts, 1);
    await engine.wake();
    expect((host.starts, host.ports.length), (2, 1));
  });

  test('пока фильм открыт, движок не закрывается', () async {
    host.isDone = isOpen = true;
    await engine.start();
    await engine.tick();
    for (var second = 0; second < 200; second += 5) {
      now = now.add(const Duration(seconds: 5));
      await engine.tick();
    }
    expect((host.starts, host.stops), (1, 0));
  });

  test('на мобильном интернете движок отдыхает, а с Wi-Fi докачивает сам', () async {
    hasWifi = false;
    await engine.start();
    await engine.tick();
    now = now.add(const Duration(minutes: 5));
    await engine.tick();
    expect((host.starts, host.stops), (1, 1));
    await engine.tick();
    expect(host.starts, 1);
    hasWifi = true;
    // Поднялся, наткнулся на соединение прежнего движка, спросил ещё раз.
    for (var second = 0; second < 3; second++) {
      await engine.tick();
    }
    expect((host.starts, host.state), (2, 'live'));
  });

  test('отдохнувший движок поднимается, когда трогают раздачу', () async {
    host.isDone = true;
    await engine.start();
    await engine.tick();
    now = now.add(const Duration(minutes: 5));
    await engine.tick();
    await engine.choose(engine.all.single, {1});
    expect((host.starts, host.asked.last), (2, 'update_only_files {"only_files":[1]}'));
  });

  test('докачанное телефон не раздаёт', () async {
    host.isDone = true;
    await engine.start();
    await engine.tick();
    expect((host.state, engine.all.single.isLive), ('paused', false));
  });

  test('без Wi-Fi торрент ждёт, а с ним продолжается сам', () async {
    await engine.start();
    hasWifi = false;
    await engine.tick();
    expect((host.state, engine.all.single.problem), ('paused', 'Жду Wi-Fi'));
    await expectLater(engine.add([1]), throwsA(isA<Unavailable>()));
    hasWifi = true;
    await engine.tick();
    expect(host.state, 'live');
    await engine.tick();
    expect(engine.all.single.problem, isNull);
  });

  test('без VPN движок поднимается без сети, а с ним привязан к туннелю', () async {
    needsVpn = true;
    await engine.start();
    await engine.tick();
    expect(host.nets, ['none']);
    expect((host.state, engine.all.single.problem), ('paused', 'Жду VPN'));
    await expectLater(engine.add([1]), throwsA(isA<Unavailable>()));
    await expectLater(engine.resume(engine.all.single), throwsA(isA<Unavailable>()));
    expect(host.asked.where((one) => one.startsWith('torrents') || one == 'start'), isEmpty);
    vpn = 'utun9';
    for (var second = 0; second < 3; second++) {
      await engine.tick();
    }
    expect(host.nets, ['none', 'utun9']);
    expect((host.state, engine.all.single.problem), ('live', null));
  });

  test('VPN пропал или сменил туннель посреди закачки: на прежней дороге не остаёмся', () async {
    needsVpn = true;
    vpn = 'utun9';
    await engine.start();
    await engine.tick();
    vpn = null;
    await engine.tick();
    expect((host.nets.last, host.ports.length), ('none', 1));
    vpn = 'utun4';
    await engine.tick();
    expect(host.nets, ['utun9', 'none', 'utun4']);
    needsVpn = false;
    await engine.tick();
    expect(host.nets.last, 'any');
  });

  test('на Mac без VPN докачанное играет, а новое не начинается', () async {
    needsVpn = true;
    host = PaperHost(isPhone: false);
    engine = make();
    await engine.start();
    await engine.tick();
    expect((host.nets.single, engine.all.single.problem), ('none', 'Жду VPN'));
    await expectLater(engine.add([1]), throwsA(isA<Unavailable>()));
    host.isDone = true;
    await engine.tick();
    expect(engine.all.single.problem, isNull);
  });

  test('не смогли узнать про VPN — значит, его нет', () async {
    final road = await TorrentRoad.find(needsVpn: true, tunnel: () async => throw Exception('нет ответа'));
    expect((road.net, road.stop), ('none', TorrentStop.vpn));
  });

  test('Mac раздаёт докачанное дальше', () async {
    host = PaperHost(isPhone: false)..isDone = true;
    engine = make();
    await engine.start();
    await engine.tick();
    expect(host.state, 'live');
  });
}
