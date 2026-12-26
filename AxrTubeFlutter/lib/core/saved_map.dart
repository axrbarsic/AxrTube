import 'dart:convert';
import 'dart:io';

import 'calm.dart';

/// Небольшая запись на диске. Меняется целиком: сбой посреди записи прежнюю не портит.
class SavedMap {
  SavedMap(this._file, {this._calm}) : _values = _read(_file);

  /// Запись дожидается паузы в прокрутке: ответа диска экран не ждёт.
  final Calm? _calm;

  final File _file;
  final Map<String, Object?> _values;

  static Map<String, Object?> _read(File file) {
    try {
      return switch (jsonDecode(file.readAsStringSync())) {
        final Map<String, Object?> map => map,
        _ => {},
      };
    } on Exception {
      return {}; // первый запуск или испорченный файл
    }
  }

  Iterable<String> get keys => _values.keys;
  Object? operator [](String key) => _values[key];

  void operator []=(String key, Object? value) => addAll({key: value});

  /// Несколько полей одной записью.
  void addAll(Map<String, Object?> changes) {
    changes.forEach((key, value) => value == null ? _values.remove(key) : _values[key] = value);
    _calm == null ? _write() : _calm.later(this, _write);
  }

  void _write() {
    final fresh = File('${_file.path}.new')..writeAsStringSync(jsonEncode(_values), flush: true);
    fresh.renameSync(_file.path);
  }
}
