import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../journal/journal.dart';

/// Файлы, которые скачиваются один раз и дальше работают без сети. Без уточнений — модель русского голоса
/// Supertonic 3 (OpenRAIL-M).
class VoicePack extends ChangeNotifier {
  VoicePack(this._folder, this._client, this._hash, {this._files = files, Uri? home}) : _home = home ?? _voice;

  static final _voice = Uri.parse(
    'https://huggingface.co/csukuangfj2/sherpa-onnx-supertonic-3-tts-int8-2026-05-11/'
    'resolve/cca5a0e6c96e1d2c720986bf7e75fcc81dee3ae4/',
  );

  /// Имя, размер и SHA-256 каждого файла.
  static const files = [
    ('duration_predictor.int8.onnx', 3700147, 'c3eb91414d5ff8a7a239b7fe9e34e7e2bf8a8140d8375ffb14718b1c639325db'),
    ('text_encoder.int8.onnx', 36416150, 'c7befd5ea8c3119769e8a6c1486c4edc6a3bc8365c67621c881bbb774b9902ff'),
    ('vector_estimator.int8.onnx', 78400833, '20cd86fa5c6effedfda0e7cffe5b0569ca401c440a0c3a1d72bf39286c0db3fd'),
    ('vocoder.int8.onnx', 25991073, 'e923d60f53f95eb1ce235f1dc33ec56d9c057823c96fa6f8acf98f32b0da6152'),
    ('tts.json', 8253, '42078d3aef1cd43ab43021f3c54f47d2d75ceb4e75f627f118890128b06a0d09'),
    ('unicode_indexer.bin', 262144, '8402ca48e5189a8950138580b0fff64db6f072f24ac07cd54ba8b2fbb9883b30'),
    ('voice.bin', 517168, '67d5209b0ee8ce6c74105ffbe12fe6a7628aea3b4ba2fcb308a4a67938a93ce8'),
  ];

  static const _patience = Duration(seconds: 30);

  final Uri _home;
  final Directory _folder;
  final http.Client _client;
  final Future<String?> Function(String path) _hash;
  final List<(String, int, String)> _files;

  String get path => _folder.path;
  int get size => _files.fold(0, (sum, file) => sum + file.$2);

  /// Все ли файлы на месте. Имя без «.part» файл получает только после проверки.
  late bool isReady = missing == 0;

  /// Сколько ещё скачать, байты.
  int get missing => _files.where((file) => !_isHere(file.$1)).fold(0, (sum, file) => sum + file.$2);

  /// То же для нескольких наборов из одной папки: общий файл считается один раз.
  static int missingIn(Iterable<VoicePack> packs) => {
    for (final pack in packs)
      for (final (name, size, _) in pack._files)
        if (!pack._isHere(name)) pack._place(name): size,
  }.values.fold(0, (sum, size) => sum + size);

  /// Сколько места занимает папка, байты.
  int get weight => weigh(_folder);
  static int weigh(Directory folder) => folder.existsSync()
      ? folder.listSync(recursive: true).whereType<File>().fold(0, (sum, file) => sum + file.lengthSync())
      : 0;

  /// Сжатые файлы лежат на телефоне уже распакованными.
  String _place(String name) => '$path/${name.replaceFirst(RegExp(r'\.gz$'), '')}';
  bool _isHere(String name) => File(_place(name)).existsSync();

  /// Какая часть скачана; `null` — сейчас не качаем.
  double? part;
  String? problem;
  bool _isStopped = false;

  /// Докачивает недостающее с того же места.
  Future<void> fetch() async {
    if (part != null || isReady) return;
    _isStopped = false;
    problem = null;
    _tell(0);
    var before = 0;
    try {
      await _folder.create(recursive: true);
      for (final file in _files) {
        if (!_isHere(file.$1)) await _pull(file, before);
        if (_isStopped) break;
        before += file.$2;
        _tell(before);
      }
      isReady = !_isStopped;
    } on Exception catch (error) {
      const AppLog('Dub').error('не скачано: $error');
      problem = error is FormatException ? 'Файл пришёл повреждённым. Попробуйте ещё раз' : 'Связь прервалась';
    }
    part = null;
    notifyListeners();
  }

  Future<void> _pull((String, int, String) file, int before) async {
    final (name, length, hash) = file;
    final draft = File('$path/$name.part')..parent.createSync(recursive: true);
    var have = draft.existsSync() ? draft.lengthSync() : 0;
    if (have < length) {
      final request = http.Request('GET', _home.resolve(name));
      if (have > 0) request.headers['range'] = 'bytes=$have-';
      final answer = await _client.send(request).timeout(_patience);
      if (answer.statusCode != 200 && answer.statusCode != 206) throw HttpException('ответ ${answer.statusCode}');
      if (answer.statusCode == 200) have = 0;
      final sink = draft.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      try {
        await for (final bytes in answer.stream.timeout(_patience)) {
          sink.add(bytes);
          have += bytes.length;
          _tell(before + have);
          if (_isStopped) break;
        }
      } finally {
        await sink.close();
      }
      if (_isStopped) return;
    }
    if (await _hash(draft.path) != hash) {
      draft.deleteSync();
      throw FormatException('сумма не та: $name');
    }
    if (name.endsWith('.gz')) {
      final from = draft.path, to = '${_place(name)}.new';
      await Isolate.run(() => File(from).openRead().transform(gzip.decoder).pipe(File(to).openWrite()));
      File(to).renameSync(_place(name));
      draft.deleteSync();
    } else {
      draft.renameSync(_place(name));
    }
  }

  int _percent = -1;

  /// Экран перерисовывается раз в процент, а не на каждый кусок.
  void _tell(int done) {
    part = done / size;
    final percent = (part! * 100).floor();
    if (percent == _percent) return;
    _percent = percent;
    notifyListeners();
  }

  /// Останавливает закачку. Скачанное остаётся.
  void stop() => _isStopped = true;

  void delete() {
    stop();
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    isReady = false;
    notifyListeners();
  }
}
