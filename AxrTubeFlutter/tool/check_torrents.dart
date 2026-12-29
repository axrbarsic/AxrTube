import 'dart:convert';
import 'dart:io';

import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/cinema/film_bytes.dart';
import 'package:axrtube/mac/rqbit_process.dart';
import 'package:axrtube/torrents/rqbit.dart';
import 'package:axrtube/torrents/torrent_road.dart';
import 'package:axrtube/torrents/torrents.dart';
import 'package:flutter_test/flutter_test.dart';

/// Живая проверка движка торрентов: `RQBIT=путь TORRENT=ссылка или файл flutter test tool/check_torrents.dart`.
void main() {
  test(
    'раздача открывается, читается с любого места, не докачавшись, и убирается вместе с файлами',
    () async {
      final folder = Directory.systemTemp.createTempSync('axr-torrents'), what = Platform.environment['TORRENT']!;
      final engine = Rqbit(
        RqbitProcess(
          File(Platform.environment['RQBIT']!),
          Directory('${folder.path}/films'),
          Directory('${folder.path}/state'),
          SavedMap(File('${folder.path}/settings.json')),
        ),
        find: () async => TorrentRoad.open,
      );
      addTearDown(engine.dispose);
      await engine.start();
      final clock = Stopwatch()..start();
      void say(String text) => stdout.writeln('${(clock.elapsedMilliseconds / 1000).toStringAsFixed(1)} с: $text');
      final torrent = await engine.add(what.startsWith('magnet:') ? utf8.encode(what) : File(what).readAsBytesSync());
      final film = torrent.films.first;
      say('${torrent.name}: ${[for (final one in torrent.films) one.name]}');
      await engine.choose(torrent, {film.index});
      await engine.resume(torrent);
      final bytes = TorrentFilm(engine.locate(Torrents.addressOf(torrent, film)), film.size);
      for (final part in [0.0, 0.7, 0.3]) {
        var got = 0;
        await for (final piece in bytes.from((film.size * part).round())) {
          got += piece.length;
          if (got > 1 << 20) break;
        }
        expect(got, greaterThan(1 << 20));
        await engine.refresh();
        say(
          'мегабайт с ${(part * 100).round()}%, скачано ${(torrent.partOf(film) * 100).round()}%, раздают ${torrent.peers}, ${torrent.speed.round()} Б/с',
        );
      }
      expect(torrent.problem, isNull);
      await engine.pause(torrent);
      await engine.refresh();
      expect(torrent.isLive, isFalse);
      await engine.resume(torrent);
      await engine.refresh();
      expect(torrent.isLive, isTrue);
      say('пауза и продолжение работают');
      await engine.remove(torrent, withFiles: true);
      await engine.refresh();
      expect(engine.all, isEmpty);
      expect([
        for (final left in Directory('${folder.path}/films').listSync(recursive: true))
          if (left is File) left.path,
      ], isEmpty);
      say('убрано вместе с файлами');
      folder.deleteSync(recursive: true);
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );
}
