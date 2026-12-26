import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../core/calm.dart';
import '../youtube/errors.dart';
import 'hls_text.dart';
import 'media_samples.dart';
import 'mp4_file.dart';
import 'piece_stream.dart';

/// Одна дорожка, которую надо скачать и собрать в файл.
class TrackJob {
  const TrackJob({required this.folder, required this.videoId, required this.track, required this.agent});

  final String folder, videoId, agent;
  final HlsTrack track;
}

/// Сколько сделано с прошлого раза и сколько байт впереди. [part] пуст, пока ничего не скачано.
typedef PullStep = ({double? part, int bytes, int speed, int left});

/// Разрешает продолжать: сколько запросов держать сразу; ноль — остановиться.
typedef AskHands = Future<int> Function(PullStep step);

/// Путь к собранному файлу или `null`, если велели остановиться.
typedef PullTrack = Future<String?> Function(TrackJob job, AskHands ask);

abstract final class TrackPull {
  static const _pictureHands = 4;

  /// Как часто двигать полоску и проверять, можно ли продолжать.
  static Duration step = const Duration(milliseconds: 500);

  /// Прямо здесь, этим же клиентом: так удобно проверять.
  static PullTrack here(http.Client client) =>
      (job, ask) => _pull(client, job, ask, Calm());

  /// В отдельном потоке со своей сетью: сотни мелких кусков, их разбор и запись экрану не мешают.
  /// Его трафик общий счётчик не видит, поэтому байты отдаются в [count].
  /// Пока [calm] занят, дорожка тянется в одну руку: память и сборщик мусора у потоков общие.
  static PullTrack apart(void Function(int bytes) count, Calm calm) =>
      (job, ask) => _pullApart(job, calm, (step) {
        count(step.bytes);
        return ask(step);
      });

  static Future<String?> _pull(http.Client client, TrackJob job, AskHands ask, Calm calm) async {
    final track = job.track, isPicture = track.isPicture, isWide = track.codec == 'mp4a.40.5';
    final list = await fetchHls(client, track.list, job.agent);
    final pieces = HlsMaster.pieces(utf8.decode(list.bodyBytes, allowMalformed: true), track.list);
    if (pieces.isEmpty) throw const FormatException('Поток пуст');
    // Дорожка и число кусков стоят в имени: чужое продолжение к начатому не приклеится.
    final part = File('${job.folder}/${job.videoId}.hls-${track.name}-${pieces.length}.part');
    final film = Mp4File(part), clock = Stopwatch()..start();
    var bytes = 0, hands = 0;
    Future<bool> goesOn({bool isFirst = false}) async {
      final average = film.count == 0 ? track.bandwidth : film.size ~/ film.count;
      final done = (
        part: isFirst ? null : film.count / pieces.length,
        bytes: bytes,
        speed: bytes * 1000 ~/ max(1, clock.elapsedMilliseconds),
        left: average * (pieces.length - film.count),
      );
      bytes = 0;
      hands = await ask(done);
      clock.reset();
      return hands > 0;
    }

    if (film.count < pieces.length && !await goesOn(isFirst: true)) return null;
    final stream = PieceStream(
      pieces.sublist(film.count),
      (link) => fetchHls(client, link, job.agent),
      // Куски картинки тяжёлые: четырёх рук хватает, и память не забивается.
      hands: () => calm.isBusy ? 1 : (isPicture ? _pictureHands : hands),
    );
    try {
      while (!stream.isEmpty) {
        final data = (await stream.take()).bodyBytes;
        film.add(isPicture ? FilmPiece.read(data) : AacPiece.read(data, isWide: isWide));
        bytes += data.length;
        // Двигать полоску и спрашивать телефон на каждом крошечном куске незачем.
        if (clock.elapsed < step && !stream.isEmpty) continue;
        if (!await goesOn()) return null;
      }
    } on Exception {
      // Успели хоть что-то: это не пустая попытка.
      if (bytes > 0 && !await goesOn()) return null;
      rethrow;
    } finally {
      stream.stop();
    }
    await calm.rest();
    film.finish(width: track.width, height: track.height);
    return part.path;
  }

  static Future<String?> _pullApart(TrackJob job, Calm calm, AskHands ask) async {
    final port = ReceivePort();
    Isolate? worker;
    SendPort? ear;
    void tell() => ear?.send(calm.isBusy);
    calm.addListener(tell);
    try {
      worker = await Isolate.spawn(
        _work,
        (port.sendPort, job),
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: 'закачка',
      );
      await for (final message in port) {
        switch (message) {
          case final SendPort found:
            ear = found;
            tell();
          case (final SendPort answer, final PullStep step):
            answer.send(await ask(step));
          case _Ready(:final path):
            return path;
          case _Failed(:final reason):
            throw reason;
          case final List<Object?> crash:
            throw HttpException('Закачка сломалась: ${crash.firstOrNull}');
          default:
            throw const HttpException('Закачка прервалась');
        }
      }
      return null;
    } finally {
      calm.removeListener(tell);
      port.close();
      worker?.kill(priority: Isolate.immediate);
    }
  }

  static Future<void> _work((SendPort, TrackJob) order) async {
    final (port, job) = order;
    final client = http.Client(), calm = Calm(), ear = ReceivePort();
    ear.listen((isBusy) => calm.follow(isBusy: isBusy as bool));
    port.send(ear.sendPort);
    try {
      final path = await _pull(client, job, (step) async {
        final answer = ReceivePort();
        port.send((answer.sendPort, step));
        return await answer.first as int;
      }, calm);
      port.send(_Ready(path));
    } on Exception catch (error) {
      port.send(_Failed(_plain(error)));
    } finally {
      ear.close();
      calm.dispose();
      client.close();
    }
  }

  /// Между потоками ошибка едет без вложенных объектов сети, но род её сохраняется.
  static Exception _plain(Exception error) => switch (error) {
    HttpFailure() || FormatException() => error,
    _ when isOffline(error) => SocketException('$error'),
    FileSystemException(:final message, :final path) => FileSystemException(message, path),
    _ => HttpException('$error'),
  };
}

class _Ready {
  const _Ready(this.path);
  final String? path;
}

class _Failed {
  const _Failed(this.reason);
  final Exception reason;
}
