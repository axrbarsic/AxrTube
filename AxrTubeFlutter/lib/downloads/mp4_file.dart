import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'media_samples.dart';

/// Собирает из кусков обычный mp4 с одной дорожкой. Байты сразу ложатся в файл, а рядом растёт опись:
/// после обрыва работа продолжается с последнего целого куска.
class Mp4File {
  Mp4File(this.file) : _notes = File('${file.path}.list') {
    _restore();
  }

  static final _brand = _box('ftyp', [...ascii.encode('isom'), 0, 0, 2, 0, ...ascii.encode('isommp42')]);
  static final int _start = _brand.length + 16;

  final File file;
  final File _notes;
  final _pieces = <_Piece>[];

  int get count => _pieces.length;
  int get size => _pieces.lastOrNull?.end ?? _start;

  void _restore() {
    if (file.existsSync() && _notes.existsSync()) {
      for (final line in _notes.readAsLinesSync()) {
        final piece = _Piece.read(line);
        if (piece == null || piece.end > file.lengthSync()) break;
        _pieces.add(piece);
      }
    }
    if (_pieces.isEmpty) {
      file.writeAsBytesSync([..._brand, ..._big(1), ...ascii.encode('mdat'), ...Uint8List(8)]);
    } else {
      file.openSync(mode: FileMode.append)
        ..truncateSync(size)
        ..closeSync();
    }
    // Недописанная строка описи иначе склеилась бы со следующей.
    _notes.writeAsStringSync(_pieces.map((piece) => '${piece.line}\n').join());
  }

  void add(MediaPiece piece) {
    // Сбрасывать на диск каждый кусок долго, а обрыв приложения записанного не теряет: длину проверит `_restore`.
    file.writeAsBytesSync(piece.bytes, mode: FileMode.append);
    final note = _Piece(size, size + piece.bytes.length, piece.rate, piece.setup, piece.samples);
    _pieces.add(note);
    _notes.writeAsStringSync('${note.line}\n', mode: FileMode.append);
  }

  /// Дописывает оглавление. [width] и [height] нужны только картинке.
  void finish({int width = 0, int height = 0}) {
    final index = _index(width, height);
    file.openSync(mode: FileMode.append)
      ..setPositionSync(_start - 8)
      ..writeFromSync(_huge(size - _brand.length))
      ..setPositionSync(size)
      ..writeFromSync(index)
      ..flushSync()
      ..closeSync();
    _notes.deleteSync();
  }

  Uint8List _index(int width, int height) {
    final isFilm = width > 0, rate = _pieces.first.rate, samples = [for (final piece in _pieces) ...piece.samples];
    // У звука время каждого куска начинается с нуля, у картинки оно сквозное.
    final spans = isFilm ? _spans(samples) : List.filled(samples.length, 1024);
    final length = spans.fold(0, (sum, span) => sum + span);
    final shifts = isFilm ? [for (final sample in samples) sample.show - sample.decode] : const <int>[];
    final first = shifts.firstOrNull ?? 0;
    const matrix = [
      0,
      1,
      0,
      0,
      ...[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0],
      ...[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 64, 0, 0, 0],
    ];
    final table = _box('stbl', [
      ..._full('stsd', [..._big(1), ...isFilm ? _film(width, height) : _sound(rate)]),
      ..._full('stts', _runs(spans)),
      if (isFilm) ..._full('ctts', _runs(shifts)),
      if (isFilm)
        ..._full(
          'stss',
          _list([
            for (final (at, one) in samples.indexed)
              if (one.isKey) at + 1,
          ]),
        ),
      ..._full('stsc', _chunks()),
      ..._full('stsz', [
        ..._big(0),
        ..._list([for (final sample in samples) sample.size]),
      ]),
      ..._full('co64', [..._big(_pieces.length), for (final piece in _pieces) ..._huge(piece.start)]),
    ]);
    return _box('moov', [
      ..._full('mvhd', [
        ..._big(0),
        ..._big(0),
        ..._big(rate),
        ..._big(length),
        ..._big(0x10000),
        1,
        0,
        ...Uint8List(10),
        ...matrix,
        ...Uint8List(24),
        ..._big(2),
      ]),
      ..._box('trak', [
        ..._full('tkhd', flags: 3, [
          ..._big(0),
          ..._big(0),
          ..._big(1),
          ..._big(0),
          ..._big(length),
          ...Uint8List(12),
          isFilm ? 0 : 1,
          0,
          0,
          0,
          ...matrix,
          ..._big(width << 16),
          ..._big(height << 16),
        ]),
        ..._box('edts', _full('elst', [..._big(1), ..._big(length), ..._big(first), 0, 1, 0, 0])),
        ..._box('mdia', [
          ..._full('mdhd', [..._big(0), ..._big(0), ..._big(rate), ..._big(length), 0x55, 0xC4, 0, 0]),
          ..._full('hdlr', [..._big(0), ...ascii.encode(isFilm ? 'vide' : 'soun'), ...Uint8List(13)]),
          ..._box('minf', [
            ...isFilm ? _full('vmhd', flags: 1, Uint8List(8)) : _full('smhd', Uint8List(4)),
            ..._box('dinf', _full('dref', [..._big(1), ..._full('url ', flags: 1, const [])])),
            ...table,
          ]),
        ]),
      ]),
    ]);
  }

  static List<int> _spans(List<Sample> samples) {
    final spans = [
      for (var at = 1; at < samples.length; at++) (samples[at].decode - samples[at - 1].decode).clamp(1, 900000),
    ];
    return [...spans, spans.lastOrNull ?? FilmPiece.rate ~/ 25];
  }

  /// Одинаковые значения подряд записываются один раз.
  static List<int> _runs(List<int> values) {
    final runs = <(int, int)>[];
    for (final value in values) {
      runs.isNotEmpty && runs.last.$2 == value ? runs.last = (runs.last.$1 + 1, value) : runs.add((1, value));
    }
    return [
      ..._big(runs.length),
      for (final (times, value) in runs) ...[..._big(times), ..._big(value)],
    ];
  }

  List<int> _chunks() {
    final runs = <(int, int)>[];
    for (final (at, piece) in _pieces.indexed) {
      if (runs.isEmpty || runs.last.$2 != piece.samples.length) runs.add((at + 1, piece.samples.length));
    }
    return [
      ..._big(runs.length),
      for (final (at, count) in runs) ...[..._big(at), ..._big(count), ..._big(1)],
    ];
  }

  List<int> _sound(int rate) {
    final setup = _pieces.first.setup, config = [5, setup.length, ...setup];
    final decoder = [4, 13 + config.length, 0x40, 0x15, ...Uint8List(11), ...config];
    return _box('mp4a', [
      ...[0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 16, 0, 0, 0, 0],
      ..._big(rate << 16),
      ..._full('esds', [3, 3 + decoder.length + 3, 0, 1, 0, ...decoder, 6, 1, 2]),
    ]);
  }

  List<int> _film(int width, int height) => _box('avc1', [
    ...[0, 0, 0, 0, 0, 0, 0, 1, ...Uint8List(16), width >> 8, width & 255, height >> 8, height & 255],
    ...[0, 72, 0, 0, 0, 72, 0, 0, 0, 0, 0, 0, 0, 1, ...Uint8List(32), 0, 24, 255, 255],
    ..._box('avcC', _pieces.first.setup),
  ]);

  static List<int> _list(List<int> values) => [..._big(values.length), for (final value in values) ..._big(value)];
  static List<int> _full(String name, List<int> body, {int flags = 0}) => _box(name, [..._big(flags), ...body]);
  static Uint8List _box(String name, List<int> body) =>
      Uint8List.fromList([..._big(body.length + 8), ...ascii.encode(name), ...body]);
  static Uint8List _big(int value) => Uint8List(4)..buffer.asByteData().setUint32(0, value);
  static Uint8List _huge(int value) => Uint8List(8)..buffer.asByteData().setUint64(0, value);
}

class _Piece {
  const _Piece(this.start, this.end, this.rate, this.setup, this.samples);

  final int start, end, rate;
  final Uint8List setup;
  final List<Sample> samples;

  String get line => jsonEncode([
    start,
    end,
    rate,
    base64Encode(setup),
    [
      for (final one in samples) ...[one.size, one.decode, one.show, one.isKey ? 1 : 0],
    ],
  ]);

  static _Piece? read(String line) {
    try {
      final [start as int, end as int, rate as int, setup as String, list as List<Object?>] =
          jsonDecode(line) as List<Object?>;
      final numbers = list.cast<int>();
      return _Piece(start, end, rate, base64Decode(setup), [
        for (var at = 0; at + 4 <= numbers.length; at += 4)
          (size: numbers[at], decode: numbers[at + 1], show: numbers[at + 2], isKey: numbers[at + 3] == 1),
      ]);
    } on Object {
      return null; // запись оборвалась на полуслове
    }
  }
}
