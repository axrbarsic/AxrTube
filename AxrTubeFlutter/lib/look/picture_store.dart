import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

import '../journal/journal.dart';

/// Картинки на диске: обложка, которую уже видели, второй раз из сети не берётся.
class PictureStore {
  PictureStore(this._folder, this._http) {
    _folder.createSync(recursive: true);
  }

  static const _limit = 200 << 20, _patience = Duration(seconds: 15), _log = AppLog('Pictures');

  final Directory _folder;
  final http.Client _http;
  final _loading = <Uri, Future<Uint8List>>{};

  /// Таких картинок у YouTube нет: крупная обложка есть не у каждого ролика.
  final _gone = <Uri>{};
  int _written = 0;

  ImageProvider of(Uri link) => StoredPicture(link, this);

  /// Один адрес одновременно качается один раз, сколько бы карточек его ни ждали.
  Future<Uint8List> bytes(Uri link) => _loading[link] ??= _read(link).whenComplete(() {
    // Без скобок `remove` вернул бы саму эту загрузку, и она вечно ждала бы собственного конца.
    _loading.remove(link);
  });

  /// Просить ещё раз бесполезно.
  bool isGone(Uri link) => _gone.contains(link);

  Future<Uint8List> _read(Uri link) async {
    final file = File('${_folder.path}/${_name(link)}');
    try {
      final saved = await file.readAsBytes();
      if (saved.isNotEmpty) return saved;
    } on FileSystemException {
      // ещё не видели
    }
    final answer = await _http
        .get(link)
        .timeout(
          _patience,
          onTimeout: () {
            _log.error('картинка не пришла за ${_patience.inSeconds} с');
            throw TimeoutException('$link');
          },
        );
    if (answer.statusCode == 404 || answer.statusCode == 410) _gone.add(link);
    if (answer.statusCode != 200 || answer.bodyBytes.isEmpty) throw HttpException('${answer.statusCode}', uri: link);
    unawaited(_save(file, answer.bodyBytes));
    return answer.bodyBytes;
  }

  Future<void> _save(File file, Uint8List bytes) async {
    try {
      final fresh = File('${file.path}.new');
      await fresh.writeAsBytes(bytes);
      await fresh.rename(file.path);
      _written += bytes.length;
      if (_written > _limit ~/ 10) {
        _written = 0;
        await trim();
      }
    } on FileSystemException {
      // нет места: картинка останется в памяти
    }
  }

  int get size => _folder.listSync().whereType<File>().fold(0, (sum, file) => sum + file.statSync().size);

  Future<void> clear() async {
    for (final file in _folder.listSync().whereType<File>()) {
      await file.delete();
    }
  }

  /// Лишнее уходит, начиная с самых старых.
  Future<void> trim() async {
    final files = [
      for (final file in _folder.listSync().whereType<File>())
        if (file.statSync() case final info) (file: file, size: info.size, time: info.modified),
    ]..sort((a, b) => b.time.compareTo(a.time));
    var total = 0;
    for (final item in files) {
      total += item.size;
      if (total > _limit) await item.file.delete();
    }
  }

  /// Имя файла из адреса: два независимых подсчёта, чтобы разные адреса не совпали.
  static String _name(Uri link) {
    var (a, b) = (0xcbf29ce484222325, 0x9e3779b97f4a7c15);
    for (final unit in '$link'.codeUnits) {
      a = (a ^ unit) * 0x100000001b3;
      b = (b ^ (unit + 31)) * 0x100000001b3 + 7;
    }
    return '${a.toUnsigned(64).toRadixString(16)}${b.toUnsigned(64).toRadixString(16)}';
  }
}

@immutable
class StoredPicture extends ImageProvider<StoredPicture> {
  const StoredPicture(this.link, this._store);

  final Uri link;
  final PictureStore _store;

  @override
  Future<StoredPicture> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(StoredPicture key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    try {
      return await decode(await ui.ImmutableBuffer.fromUint8List(await _store.bytes(link)));
    } on Object {
      // Неудачу не запоминаем: сеть ещё появится.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is StoredPicture && other.link == link && other._store == _store;

  @override
  int get hashCode => Object.hash(link, _store);
}
