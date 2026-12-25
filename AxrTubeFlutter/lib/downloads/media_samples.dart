import 'dart:typed_data';

/// Один отсчёт дорожки: пакет звука или кадр.
typedef Sample = ({int size, int decode, int show, bool isKey});

/// Кусок потока, разобранный на отсчёты: их байты подряд и описание дорожки для заголовка mp4.
class MediaPiece {
  const MediaPiece(this.bytes, this.samples, this.setup, this.rate);

  final Uint8List bytes;
  final List<Sample> samples;

  /// Настройка декодера.
  final Uint8List setup;

  /// Делений времени в секунде.
  final int rate;
}

/// Пакеты AAC с заголовками ADTS, перед ними бывает метка ID3.
abstract final class AacPiece {
  static const _rates = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350];

  /// [isWide] — HE-AAC: верхние частоты декодер достраивает сам, настоящая частота вдвое выше.
  static MediaPiece read(Uint8List data, {required bool isWide}) {
    final out = BytesBuilder(copy: false), samples = <Sample>[];
    var at = _afterTag(data), kind = 0, tone = 0, channels = 0;
    while (at + 7 <= data.length) {
      if (data[at] != 0xFF || data[at + 1] & 0xF6 != 0xF0) throw const FormatException('Это не AAC');
      final head = data[at + 1] & 1 == 1 ? 7 : 9;
      final length = (data[at + 3] & 3) << 11 | data[at + 4] << 3 | data[at + 5] >> 5;
      if (length <= head || at + length > data.length) throw const FormatException('Звук оборван');
      kind = (data[at + 2] >> 6) + 1;
      tone = data[at + 2] >> 2 & 15;
      channels = (data[at + 2] & 1) << 2 | data[at + 3] >> 6;
      final time = samples.length * 1024;
      samples.add((size: length - head, decode: time, show: time, isKey: true));
      out.add(Uint8List.sublistView(data, at + head, at + length));
      at += length;
    }
    if (samples.isEmpty || tone >= _rates.length) throw const FormatException('Звука нет');
    // Частоты в таблице идут по убыванию, удвоенная стоит на три места раньше.
    final setup = isWide && tone >= 3
        ? _bits([(5, 5), (tone, 4), (channels, 4), (tone - 3, 4), (kind, 5), (0, 3)])
        : _bits([(kind, 5), (tone, 4), (channels, 4), (0, 3)]);
    return MediaPiece(out.takeBytes(), samples, setup, _rates[tone]);
  }

  static int _afterTag(Uint8List data) {
    var at = 0;
    while (at + 10 <= data.length && data[at] == 0x49 && data[at + 1] == 0x44 && data[at + 2] == 0x33) {
      at += 10 + (data[at + 6] << 21 | data[at + 7] << 14 | data[at + 8] << 7 | data[at + 9]);
    }
    return at;
  }

  static Uint8List _bits(List<(int, int)> parts) {
    var all = 0, count = 0;
    for (final (value, size) in parts) {
      all = all << size | value;
      count += size;
    }
    final bytes = (count + 7) ~/ 8;
    all <<= bytes * 8 - count;
    return Uint8List.fromList([for (var index = bytes - 1; index >= 0; index--) all >> index * 8 & 255]);
  }
}

/// Кадры H.264 из куска MPEG-TS.
abstract final class FilmPiece {
  static const _packet = 188, rate = 90000;

  static MediaPiece read(Uint8List data) {
    final out = BytesBuilder(), samples = <Sample>[];
    Uint8List? sps, pps;
    for (final frame in _frames(data)) {
      var size = 0, isKey = false;
      for (final (from, to) in _units(frame.bytes)) {
        final unit = Uint8List.sublistView(frame.bytes, from, to), kind = unit[0] & 31;
        if (kind == 7) sps ??= Uint8List.fromList(unit);
        if (kind == 8) pps ??= Uint8List.fromList(unit);
        // Настройки уходят в заголовок файла, разделители кадров в mp4 не нужны.
        if (kind == 7 || kind == 8 || kind == 9) continue;
        if (kind == 5) isKey = true;
        out
          ..add(_long(unit.length))
          ..add(unit);
        size += 4 + unit.length;
      }
      if (size > 0) samples.add((size: size, decode: frame.decode, show: frame.show, isKey: isKey));
    }
    if (samples.isEmpty || sps == null || pps == null) throw const FormatException('Картинки нет');
    final setup = Uint8List.fromList([
      ...[1, sps[1], sps[2], sps[3], 0xFF, 0xE1, sps.length >> 8, sps.length & 255],
      ...sps,
      ...[1, pps.length >> 8, pps.length & 255],
      ...pps,
    ]);
    return MediaPiece(out.takeBytes(), samples, setup, rate);
  }

  static Uint8List _long(int value) => Uint8List(4)..buffer.asByteData().setUint32(0, value);

  static Iterable<({Uint8List bytes, int decode, int show})> _frames(Uint8List data) sync* {
    BytesBuilder? open;
    int? film;
    for (var at = 0; at + _packet <= data.length; at += _packet) {
      if (data[at] != 0x47) throw const FormatException('Кусок повреждён');
      final pid = (data[at + 1] & 31) << 8 | data[at + 2], begins = data[at + 1] & 64 != 0, flags = data[at + 3];
      if (flags & 16 == 0) continue;
      final from = at + 4 + (flags & 32 == 0 ? 0 : data[at + 4] + 1), end = at + _packet;
      if (from >= end) continue;
      if (begins && from + 9 <= end && data[from] == 0 && data[from + 1] == 0 && data[from + 2] == 1) {
        if (data[from + 3] & 0xF0 == 0xE0) film ??= pid;
      }
      if (pid != film) continue;
      if (begins) {
        if (open != null) yield _frame(open.takeBytes());
        open = BytesBuilder();
      }
      open?.add(Uint8List.sublistView(data, from, end));
    }
    if (open != null) yield _frame(open.takeBytes());
  }

  static ({Uint8List bytes, int decode, int show}) _frame(Uint8List pes) {
    int time(int at) =>
        (pes[at] >> 1 & 7) << 30 | pes[at + 1] << 22 | (pes[at + 2] >> 1) << 15 | pes[at + 3] << 7 | pes[at + 4] >> 1;
    if (pes[7] & 0x80 == 0) throw const FormatException('Кадр без времени');
    final show = time(9), decode = pes[7] & 0x40 == 0 ? show : time(14);
    return (bytes: Uint8List.sublistView(pes, 9 + pes[8]), decode: decode, show: show);
  }

  /// Границы частей кадра между метками 00 00 01.
  static List<(int, int)> _units(Uint8List data) {
    final starts = <int>[];
    for (var at = 0; at + 3 <= data.length; at++) {
      if (data[at + 2] > 1) {
        at += 2;
      } else if (data[at] == 0 && data[at + 1] == 0 && data[at + 2] == 1) {
        starts.add(at + 3);
        at += 2;
      }
    }
    return [
      for (var index = 0; index < starts.length; index++)
        if (_end(data, starts[index], index + 1 < starts.length ? starts[index + 1] - 3 : data.length) case final end
            when end > starts[index])
          (starts[index], end),
    ];
  }

  /// Нули перед следующей меткой к части не относятся.
  static int _end(Uint8List data, int from, int to) {
    while (to > from && data[to - 1] == 0) {
      to--;
    }
    return to;
  }
}
