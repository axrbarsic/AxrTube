import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../downloads/saved_sound.dart';
import '../downloads/sound_download.dart';
import 'beacon.dart';
import 'lender.dart';
import 'seal.dart';

/// Спрашивает соседей и забирает у них готовые ролики.
class Borrower {
  Borrower(this._client, this._seal, this._folder, this._freeSpace);

  static const _quick = Duration(seconds: 4), _patience = Duration(seconds: 15);
  static final _types = {'sound': RegExp(r'^(m4a|webm)$'), 'film': RegExp(r'^film$'), 'captions': RegExp(r'^vtt$')};

  final http.Client _client;
  final Seal _seal;
  final Directory _folder;
  final Future<int> Function() _freeSpace;

  static Uri _link(Address to, String path) => Uri(scheme: 'http', host: to.host, port: to.port, path: path);

  /// Что сосед говорит о себе; `null` — не отозвался или не наш.
  Future<Object?> ask(Address to, String path) async =>
      _read(path, () async => _client.get(_link(to, path), headers: await _seal.of('GET $path', '')));

  /// Просьба телевизору.
  Future<Object?> tell(Address to, Object? order) {
    const path = Lender.order;
    final body = jsonEncode(order);
    return _read(
      path,
      () async => _client.post(_link(to, path), headers: await _seal.of('POST $path', body), body: utf8.encode(body)),
    );
  }

  Future<Object?> _read(String path, Future<http.Response> Function() send) async {
    try {
      final answer = await send().timeout(_quick);
      if (answer.statusCode != HttpStatus.ok) return null;
      final text = utf8.decode(answer.bodyBytes, allowMalformed: true), headers = answer.headers;
      final isOurs = await _seal.isOurs(path, text, at: headers[Seal.time], signed: headers[Seal.sign]);
      return isOurs ? jsonDecode(text) : null;
    } on Exception {
      return null;
    }
  }

  /// Копия готового ролика. `null` — отменили; всё, что помешало, приходит исключением.
  Future<SavedSound?> take(Address from, DownloadOrder order) async {
    try {
      return await _take(from, order);
    } finally {
      for (final name in _types.keys) {
        final part = _part(order.video.id, name);
        if (part.existsSync()) part.deleteSync();
      }
    }
  }

  Future<SavedSound?> _take(Address from, DownloadOrder order) async {
    final id = order.video.id, wantsFilm = order.pictureSide != null, share = wantsFilm ? 0.1 : 1.0;
    final sound = await _file(from, order, 'sound', (part) => part * share);
    if (sound == null) return null;
    final film = wantsFilm ? await _file(from, order, 'film', (part) => share + part * (1 - share)) : null;
    if (wantsFilm && film == null) return null;
    try {
      final captions = await _file(from, order, 'captions', (_) => 1);
      captions?.$1.renameSync('${_folder.path}/$id.vtt');
    } on Exception {
      // Без субтитров звук тоже нужен.
    }
    if (order.isCancelled()) return null;
    await order.rest();
    return SavedSound.keep(
      order.video,
      _folder,
      sound: sound.$1,
      type: sound.$2,
      film: film?.$1,
      isFresh: order.isFresh(),
    );
  }

  /// Своё имя у начатого: продолжать им закачку с YouTube нельзя.
  File _part(String id, String name) => File('${_folder.path}/$id.lent-$name.part');

  Future<(File, String)?> _file(Address from, DownloadOrder order, String name, double Function(double) place) async {
    final path = '/${order.video.id}/$name', file = _part(order.video.id, name);
    final request = http.Request('GET', _link(from, path))..headers.addAll(await _seal.of('GET $path', ''));
    final answer = await _client.send(request).timeout(_patience), size = answer.contentLength;
    final type = answer.headers['x-axr-type'] ?? '';
    if (answer.statusCode != HttpStatus.ok || size == null || size == 0 || !_types[name]!.hasMatch(type)) {
      await answer.stream.listen(null).cancel();
      throw HttpException('Сосед не отдал $name (${answer.statusCode})');
    }
    final missing = size + SoundDownload.reserve - await _freeSpace();
    if (missing > 0) {
      await answer.stream.listen(null).cancel();
      throw NoSpace(missing);
    }
    final out = await file.open(mode: FileMode.write), clock = Stopwatch()..start();
    var have = 0;
    try {
      await for (final bytes in answer.stream.timeout(_patience)) {
        if (order.isCancelled()) return null;
        await out.writeFrom(bytes);
        have += bytes.length;
        order.onProgress(place(have / size), have * 1000 ~/ (clock.elapsedMilliseconds + 1));
        await order.rest();
      }
    } finally {
      await out.close();
    }
    if (have != size) throw HttpException('Сосед прервался на $have из $size');
    return (file, type);
  }
}
