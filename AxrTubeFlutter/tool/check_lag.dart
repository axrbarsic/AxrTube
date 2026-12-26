// Замер: насколько закачка занимает поток экрана. Куски отдаёт свой сервер в соседнем потоке.
//   dart run tool/check_lag.dart [--here]   — с ключом работает в самом потоке экрана, для сравнения
//   dart run tool/check_lag.dart --scroll   — экран листают, закачка уступает
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:axrtube/core/calm.dart';
import 'package:axrtube/downloads/hls_download.dart';
import 'package:axrtube/downloads/hls_text.dart';
import 'package:axrtube/downloads/track_pull.dart';
import 'package:axrtube/youtube/player_info.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:http/http.dart' as http;

const _pieces = 400;

/// Кусок звука около 35 КБ, как у YouTube.
final _piece = Uint8List.fromList([
  for (var index = 0; index < 130; index++) ...[
    ...[0xFF, 0xF1, 0x5C, 0x80 | 270 >> 11, 270 >> 3 & 255, (270 & 7) << 5 | 0x1F, 0xFC],
    ...List.filled(263, index),
  ],
]);

Future<void> _serve(SendPort ready) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  ready.send(server.port);
  server.listen((request) async {
    final path = request.uri.path;
    if (path.endsWith('/list')) {
      request.response.add(utf8.encode([for (var i = 0; i < _pieces; i++) '#EXTINF:5,\n$path/$i'].join('\n')));
    } else {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      request.response.add(_piece);
    }
    unawaited(request.response.close());
  });
}

Future<void> main(List<String> arguments) async {
  final ready = ReceivePort(), server = await Isolate.spawn(_serve, ready.sendPort), port = await ready.first as int;
  final folder = Directory.systemTemp.createTempSync('lag'), client = http.Client();
  const info = PlayerInfo(
    videoId: 'a',
    title: '',
    channel: '',
    duration: Duration.zero,
    isLive: false,
    hls: null,
    formats: [],
  );
  final source = PlayableSource(info: info, url: Uri.parse('http://127.0.0.1:$port/m'), agent: 'x', isHls: true);
  // Как будто экран листают без остановки.
  final calm = Calm()..follow(isBusy: arguments.contains('--scroll'));
  final pull = arguments.contains('--here') ? TrackPull.here(client) : TrackPull.apart((_) {}, calm);
  final gaps = <int>[], clock = Stopwatch()..start();
  var last = 0;
  // Как экран на 120 Гц: просим слово каждые восемь миллисекунд и смотрим, на сколько опоздали.
  final beat = Timer.periodic(const Duration(milliseconds: 8), (_) {
    gaps.add(clock.elapsedMicroseconds - last);
    last = clock.elapsedMicroseconds;
  });
  final download = HlsDownload(folder, client, (_) async => source, Future<void>.delayed, pull);
  await Future.wait([
    for (var film = 0; film < 4; film++)
      download.save(
        'film$film',
        source,
        HlsMaster.read('', source.url),
        pick: (_) => HlsTrack(list: Uri.parse('http://127.0.0.1:$port/$film/list'), codec: 'mp4a.40.5'),
        mayGoOn: (_) async => true,
        onProgress: (_, _) {},
        hands: () => 4,
      ),
  ]);
  beat.cancel();
  gaps.sort();
  final late = gaps.where((gap) => gap > 10500).length;
  stdout.writeln(
    '${clock.elapsedMilliseconds} мс, кадров ${gaps.length}, опоздали $late (${late * 100 ~/ gaps.length}%), '
    'худшая пауза ${gaps.last / 1000} мс',
  );
  server.kill();
  client.close();
  folder.deleteSync(recursive: true);
  exit(0);
}
