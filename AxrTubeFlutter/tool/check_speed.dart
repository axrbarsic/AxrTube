// Живой замер: как быстро YouTube отдаёт куски звука при разном числе одновременных запросов.
//   dart run tool/check_speed.dart <id ролика>
import 'dart:convert';
import 'dart:io';

import 'package:axrtube/downloads/hls_text.dart';
import 'package:axrtube/downloads/piece_stream.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:http/http.dart' as http;

Future<void> main(List<String> arguments) async {
  final client = http.Client();
  try {
    final source = await SourceResolver(
      InnerTube(client),
      client,
    ).resolve(arguments.first, audioOnly: true, lightest: true, forSaving: true);
    if (!source.isHls) return stdout.writeln('Поток не HLS');
    Future<String> text(Uri link) async => utf8.decode((await fetchHls(client, link, source.agent)).bodyBytes);
    final track = HlsMaster.read(await text(source.url), source.url).sound(lightest: true)!;
    final pieces = HlsMaster.pieces(await text(track.list), track.list);
    stdout.writeln(
      'дорожка ${track.name}, кусков ${pieces.length}, серверов ${pieces.map((one) => one.host).toSet().length}',
    );
    var at = 0;
    for (final hands in const [1, 4, 8, 16]) {
      final mine = pieces.skip(at).take(48).toList(), clock = Stopwatch()..start();
      at += 48;
      var bytes = 0;
      final stream = PieceStream(mine, (link) => fetchHls(client, link, source.agent), hands: () => hands);
      while (!stream.isEmpty) {
        bytes += (await stream.take()).bodyBytes.length;
      }
      final spent = clock.elapsedMilliseconds;
      stdout.writeln(
        'соединений $hands: ${mine.length * 1000 ~/ spent} кусков/с, ${bytes ~/ spent} КБ/с, кусок ${bytes ~/ mine.length} Б',
      );
    }
  } finally {
    client.close();
  }
}
