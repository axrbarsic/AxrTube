import 'dart:convert';
import 'dart:io';

import '../app/version.dart';

/// Что просили сделать.
/// [roles] — роли и номера их голосов; пусто — читает один рассказчик.
typedef TaleTask = ({String text, int speaker, String? target, String music, Map<String, int> roles});

/// Сделанное по порядку, строка за строкой. Оборванная последняя строка не считается.
class TaleLog {
  TaleLog(this._file) {
    if (!_file.existsSync()) return;
    final lines = _file.readAsStringSync().split('\n');
    for (final line in lines.take(lines.length - 1)) {
      try {
        rows.add(jsonDecode(line) as Map<String, Object?>);
      } on FormatException {
        break;
      }
    }
    cut(rows.length);
  }

  final File _file;
  final rows = <Map<String, Object?>>[];

  void add(Map<String, Object?> row) {
    rows.add(row);
    _file.writeAsStringSync('${jsonEncode(row)}\n', mode: FileMode.append, flush: true);
  }

  /// Остаются первые [count] строк.
  void cut(int count) {
    rows.length = count;
    _file.writeAsStringSync([for (final row in rows) '${jsonEncode(row)}\n'].join(), flush: true);
  }
}

/// Рабочий стол: всё, что уже сделано для видео. Приложение вылетело — работа продолжится отсюда.
class TaleDesk {
  TaleDesk(this._folder) {
    if (!_order.existsSync()) return;
    try {
      final about = jsonDecode(_order.readAsStringSync()) as Map<String, Object?>;
      task = (
        text: about['text']! as String,
        speaker: about['speaker']! as int,
        target: about['target'] as String?,
        music: about['music']! as String,
        roles: (about['roles'] as Map? ?? const {}).cast(),
      );
      // Куски видео от другой версии могут не подойти друг к другу.
      if (about['version'] != appVersion) {
        if (_parts.existsSync()) _parts.deleteSync(recursive: true);
        _write(task!);
      }
    } on Object {
      clear();
    }
  }

  /// Столько запусков подряд без толку — дальше только по просьбе человека.
  static const _patience = 2, _never = 99;

  final Directory _folder;
  TaleTask? task;

  File get _order => File('${_folder.path}/task.json');
  File get _tries => File('${_folder.path}/tries');
  Directory get _parts => Directory('${_folder.path}/parts');

  /// Голос без музыки и он же с музыкой; второй появляется только целиком.
  File get sound => File('${_folder.path}/sound.pcm');
  File get mixed => File('${_folder.path}/mixed.pcm');

  /// Кусок видео; появляется тоже только целиком.
  File part(int number) => File('${_parts.path}/$number.mp4');
  File get draft => File('${_parts.path}/draft.mp4');

  TaleLog get words => TaleLog(File('${_folder.path}/words.jsonl'));
  TaleLog get said => TaleLog(File('${_folder.path}/said.jsonl'));

  void begin(TaleTask next) {
    clear();
    _folder.createSync(recursive: true);
    _write(next);
    task = next;
  }

  void _write(TaleTask task) {
    final fresh = File('${_order.path}.new')
      ..writeAsStringSync(
        jsonEncode({
          'text': task.text,
          'speaker': task.speaker,
          'target': task.target,
          'music': task.music,
          'roles': task.roles,
          'version': appVersion,
        }),
        flush: true,
      );
    fresh.renameSync(_order.path);
  }

  void openParts() => _parts.createSync(recursive: true);

  int get _count => _tries.existsSync() ? int.tryParse(_tries.readAsStringSync()) ?? 0 : 0;

  /// Можно ли продолжить самому, без спроса.
  bool get isWilling => task != null && _count < _patience;
  void start() => _tries.writeAsStringSync('${_count >= _never ? 1 : _count + 1}', flush: true);
  void progress() {
    if (_tries.existsSync() && _count < _never) _tries.deleteSync();
  }

  /// Человек остановил сам: без него не продолжаем.
  void hold() {
    if (task != null) _tries.writeAsStringSync('$_never', flush: true);
  }

  int get weight => _folder.existsSync()
      ? _folder.listSync(recursive: true).whereType<File>().fold(0, (sum, file) => sum + file.lengthSync())
      : 0;

  void clear() {
    task = null;
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
  }
}
