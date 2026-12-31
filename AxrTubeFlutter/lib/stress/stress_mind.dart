import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Умножение на обученные веса, четыре числа за раз.
class _Layer {
  _Layer(_Reader file, this.inputs, this.outputs)
    : _weights = file.whole(inputs * outputs),
      _bias = file.floats(outputs);

  final int inputs, outputs;
  final Float32List _weights, _bias;

  /// Строки [rows] по [inputs] чисел превращает в строки по [outputs].
  Float32List call(Float32List rows) {
    final count = rows.length ~/ inputs, result = Float32List(count * outputs);
    if (outputs % 4 != 0) {
      for (var row = 0; row < count; row++) {
        for (var out = 0; out < outputs; out++) {
          var sum = _bias[out];
          for (var at = 0; at < inputs; at++) {
            sum += rows[row * inputs + at] * _weights[at * outputs + out];
          }
          result[row * outputs + out] = sum;
        }
      }
      return result;
    }
    final fours = outputs ~/ 4;
    final weights = Float32x4List.sublistView(_weights), bias = Float32x4List.sublistView(_bias);
    final sums = Float32x4List.sublistView(result);
    for (var row = 0; row < count; row++) {
      final start = row * fours;
      for (var out = 0; out < fours; out++) {
        sums[start + out] = bias[out];
      }
      for (var at = 0; at < inputs; at++) {
        final value = Float32x4.splat(rows[row * inputs + at]), from = at * fours;
        for (var out = 0; out < fours; out++) {
          sums[start + out] += weights[from + out] * value;
        }
      }
    }
    return result;
  }
}

/// Выравнивает каждую строку: среднее ноль, разброс один, потом обученные поправки.
class _Norm {
  _Norm(_Reader file) : _scale = file.floats(StressMind.width), _shift = file.floats(StressMind.width);

  final Float32List _scale, _shift;

  void call(Float32List rows) {
    const width = StressMind.width;
    for (var start = 0; start < rows.length; start += width) {
      var mean = 0.0, spread = 0.0;
      for (var at = 0; at < width; at++) {
        mean += rows[start + at];
      }
      mean /= width;
      for (var at = 0; at < width; at++) {
        final off = rows[start + at] - mean;
        spread += off * off;
      }
      final scale = 1 / sqrt(spread / width + 1e-12);
      for (var at = 0; at < width; at++) {
        rows[start + at] = (rows[start + at] - mean) * scale * _scale[at] + _shift[at];
      }
    }
  }
}

class _Block {
  _Block(_Reader file)
    : _ask = _Layer(file, StressMind.width, StressMind.width),
      _key = _Layer(file, StressMind.width, StressMind.width),
      _value = _Layer(file, StressMind.width, StressMind.width),
      _join = _Layer(file, StressMind.width, StressMind.width),
      _first = _Norm(file),
      _wide = _Layer(file, StressMind.width, StressMind.width * 3),
      _narrow = _Layer(file, StressMind.width * 3, StressMind.width),
      _second = _Norm(file);

  static const _heads = 12, _size = StressMind.width ~/ _heads;

  final _Layer _ask, _key, _value, _join, _wide, _narrow;
  final _Norm _first, _second;

  Float32List call(Float32List rows) {
    final seen = _join(_look(rows));
    for (var at = 0; at < rows.length; at++) {
      seen[at] += rows[at];
    }
    _first(seen);
    final thought = _wide(seen);
    for (var at = 0; at < thought.length; at++) {
      thought[at] = _gelu(thought[at]);
    }
    final result = _narrow(thought);
    for (var at = 0; at < result.length; at++) {
      result[at] += seen[at];
    }
    _second(result);
    return result;
  }

  Float32List _look(Float32List rows) {
    const width = StressMind.width;
    final ask = _ask(rows), key = _key(rows), value = _value(rows), count = rows.length ~/ width;
    final result = Float32List(rows.length), shares = Float64List(count);
    for (var head = 0; head < _heads; head++) {
      for (var row = 0; row < count; row++) {
        final from = row * width + head * _size;
        var top = double.negativeInfinity;
        for (var other = 0; other < count; other++) {
          final to = other * width + head * _size;
          var sum = 0.0;
          for (var at = 0; at < _size; at++) {
            sum += ask[from + at] * key[to + at];
          }
          shares[other] = sum / _root;
          top = max(top, shares[other]);
        }
        var whole = 0.0;
        for (var other = 0; other < count; other++) {
          whole += shares[other] = exp(shares[other] - top);
        }
        for (var other = 0; other < count; other++) {
          final share = shares[other] / whole, to = other * width + head * _size;
          for (var at = 0; at < _size; at++) {
            result[from + at] += share * value[to + at];
          }
        }
      }
    }
    return result;
  }

  static final _root = sqrt(_size);

  static double _gelu(double x) {
    // Интеграл ошибок по Абрамовицу и Стиган, точность 1e-7.
    final z = x.abs() / sqrt2, t = 1 / (1 + 0.3275911 * z);
    final tail =
        t * (0.254829592 + t * (-0.284496736 + t * (1.421413741 + t * (-1.453152027 + t * 1.061405429)))) * exp(-z * z);
    return x * 0.5 * (x < 0 ? tail : 2 - tail);
  }
}

class _Reader {
  _Reader(this._bytes);

  final Uint8List _bytes;
  int _place = 0;

  Uint8List take(int length) => Uint8List.sublistView(_bytes, _place, _place += length);
  int count() => ByteData.sublistView(take(4)).getUint32(0, Endian.little);

  Float32List floats(int length) {
    final data = ByteData.sublistView(take(length * 4));
    return Float32List.fromList([for (var at = 0; at < length; at++) data.getFloat32(at * 4, Endian.little)]);
  }

  (Int8List, double, int) packed(int length) {
    final head = ByteData.sublistView(take(8));
    return (Int8List.sublistView(take(length)), head.getFloat32(0, Endian.little), head.getInt32(4, Endian.little));
  }

  Float32List whole(int length) {
    final (values, scale, zero) = packed(length);
    final result = Float32List(length);
    for (var at = 0; at < length; at++) {
      result[at] = (values[at] - zero) * scale;
    }
    return result;
  }
}

/// Выбирает по смыслу: «старый за́мок» или «ключ и замо́к». Модель tiny2 из RUAccent (MIT), посчитана прямо здесь.
class StressMind {
  factory StressMind(Uint8List bytes) {
    final file = _Reader(bytes), words = LineSplitter.split(utf8.decode(file.take(file.count()))).toList();
    return StressMind._(file, {
      for (final (index, word) in words.indexed) word: index,
      '<w>': _open,
      '</w>': _open + 1,
    });
  }

  StressMind._(_Reader file, this._known)
    : _words = file.packed((_open + 2) * width),
      _places = file.packed(_longest * width),
      _norm = _Norm(file),
      _blocks = [for (var block = 0; block < 3; block++) _Block(file)],
      _before = _Layer(file, width, width),
      _last = _Layer(file, width, 2);

  static const width = 264, _longest = 512, _open = 30522;
  static final _parts = RegExp(r'</?w>|[\p{L}\p{N}_]+|[^\p{L}\p{N}_\s]', unicode: true);
  static final _loose = RegExp(r'\s+(?=[,.?!:;…])');

  final Map<String, int> _known;
  final (Int8List, double, int) _words, _places;
  final _Norm _norm;
  final List<_Block> _blocks;
  final _Layer _before, _last;

  /// Какое чтение подходит: [variants] вида «з+амок». Слово стоит в [text] от [from] до [to].
  String choose(String text, int from, int to, List<String> variants) {
    final marked = '${text.substring(0, from)} <w>${text.substring(from, to).toLowerCase()}</w> ${text.substring(to)}';
    final context = marked.replaceAll(_loose, '');
    final scores = {for (final one in variants) one: score(context, one)};
    return variants.reduce((a, b) => scores[b]! > scores[a]! ? b : a);
  }

  /// Насколько чтение подходит, от 0 до 1.
  double score(String context, String variant) {
    final ids = [_known['[CLS]']!, ..._split(context), _known['[SEP]']!, ..._split(variant), _known['[SEP]']!];
    if (ids.length > _longest) return 0;
    var rows = Float32List(ids.length * width);
    final (words, wordScale, wordZero) = _words;
    final (places, placeScale, placeZero) = _places;
    for (final (row, id) in ids.indexed) {
      for (var at = 0; at < width; at++) {
        rows[row * width + at] =
            (words[id * width + at] - wordZero) * wordScale + (places[row * width + at] - placeZero) * placeScale;
      }
    }
    _norm(rows);
    for (final block in _blocks) {
      rows = block(rows);
    }
    final summary = _before(Float32List.sublistView(rows, 0, width));
    for (var at = 0; at < width; at++) {
      summary[at] = max(0, summary[at]);
    }
    final answer = _last(summary);
    return 1 / (1 + exp(answer[0] - answer[1]));
  }

  /// Слова режутся на знакомые модели куски, начиная с самого длинного.
  Iterable<int> _split(String text) sync* {
    for (final match in _parts.allMatches(text)) {
      final word = match[0]!, pieces = <int>[];
      for (var start = 0; start < word.length;) {
        var end = word.length;
        int? found;
        for (; end > start; end--) {
          found = _known['${start > 0 ? '##' : ''}${word.substring(start, end)}'];
          if (found != null) break;
        }
        if (found == null) {
          pieces
            ..clear()
            ..add(_known['[UNK]']!);
          break;
        }
        pieces.add(found);
        start = end;
      }
      yield* pieces;
    }
  }
}
