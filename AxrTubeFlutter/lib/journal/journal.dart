import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'journal_record.dart';

/// Журнал приложения на самом телефоне: по файлу на день. Каждая строка сразу уходит в файл,
/// поэтому переживает сбой. Место ограничено, старые дни удаляются сами.
class Journal {
  Journal(this._folder, {this.days = 14, this.dayBytes = 4 << 20, this._now = DateTime.now});

  /// Куда пишут все части приложения; в тестах журнала нет.
  static Journal? shared;

  /// Одинаковые строки подряд за это время складываются в одну.
  static const _window = Duration(minutes: 1);

  final Directory _folder;
  final int days, dayBytes;
  final DateTime Function() _now;
  JournalRecord? _last;
  int _repeats = 0;
  String? _day;

  void add(JournalLevel level, String area, String text) {
    final record = JournalRecord(at: _now(), level: level, area: area, text: JournalScrubber.clean(text));
    if (_last case final last? when last.repeats(record) && record.at.difference(last.at) < _window) {
      _repeats++;
      return;
    }
    _writeRepeats();
    _last = record;
    _write(record);
  }

  /// Файлы журнала, новые первыми.
  List<File> get files {
    _writeRepeats();
    if (!_folder.existsSync()) return [];
    return _folder.listSync().whereType<File>().where((file) => file.path.endsWith('.jsonl')).toList()
      ..sort((a, b) => b.path.compareTo(a.path));
  }

  static const fileName = 'AxrTube-journal.txt';

  /// Свежие дни одним текстом, чтобы отправить его с любой связью. Старое, что не влезло, остаётся на телефоне.
  String text({int limit = 3 << 20}) {
    final days = <String>[];
    var room = limit;
    for (final file in files) {
      if (room <= 0) break;
      var day = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
      // Важнее всего конец дня: у длинного отрезается начало, по целую строку.
      if (day.length > room) day = day.substring(day.indexOf('\n', day.length - room) + 1);
      room -= day.length;
      days.insert(0, day);
    }
    return days.join('\n');
  }

  /// Тот же текст файлом рядом с журналом: другим приложениям отдают файл.
  File bundle() => File('${_folder.path}/$fileName')..writeAsStringSync(text());

  /// Ошибки и то, что было перед каждой: столько можно вставить прямо в сообщение.
  String digest({int limit = 30000}) {
    const before = 5;
    final all = JournalRecord.readAll(text()), kept = <String>[];
    var room = limit, sinceError = before + 1;
    for (final record in all.reversed) {
      sinceError = record.level == JournalLevel.notice ? sinceError + 1 : 0;
      if (sinceError > before) continue;
      if ((room -= record.line.length + 1) < 0) break;
      kept.add(record.line);
    }
    return kept.reversed.join('\n');
  }

  /// Последние ошибки и отметки, новые первыми.
  List<JournalRecord> problems({int count = 200}) {
    final found = <JournalRecord>[];
    for (final file in files) {
      if (found.length >= count) break;
      final text = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
      final records = JournalRecord.readAll(text).reversed.where((record) => record.level != JournalLevel.notice);
      found.addAll(records.take(count - found.length));
    }
    return found;
  }

  void clear() {
    _last = null;
    _repeats = 0;
    _day = null;
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
  }

  void _writeRepeats() {
    final last = _last;
    if (_repeats == 0 || last == null) return;
    _write(JournalRecord(at: last.at, level: last.level, area: last.area, text: last.text, times: _repeats));
    _repeats = 0;
  }

  void _write(JournalRecord record) {
    try {
      final day = _name(record.at), file = File('${_folder.path}/$day.jsonl');
      if (day != _day) {
        _folder.createSync(recursive: true);
        _removeOld(record.at);
        // Сбой мог оборвать строку на середине: новая не должна к ней прилипнуть.
        if (file.existsSync() && file.lengthSync() > 0) file.writeAsStringSync('\n', mode: FileMode.append);
        _day = day;
      }
      final bytes = utf8.encode('${record.line}\n'), used = file.existsSync() ? file.lengthSync() : 0;
      // Под конец дневного запаса место остаётся только ошибкам.
      final limit = record.level == JournalLevel.notice ? dayBytes * 3 ~/ 4 : dayBytes;
      if (used + bytes.length <= limit) file.writeAsBytesSync(bytes, mode: FileMode.append);
    } on FileSystemException catch (error) {
      debugPrint('Журнал не пишется: $error');
    }
  }

  void _removeOld(DateTime now) {
    final oldest = _name(now.subtract(Duration(days: days)));
    for (final file in _folder.listSync().whereType<File>()) {
      if (file.uri.pathSegments.last.compareTo(oldest) < 0) file.deleteSync();
    }
  }

  static String _name(DateTime time) => time.toLocal().toIso8601String().split('T').first;
}

/// Записи одной части приложения.
class AppLog {
  const AppLog(this.area);

  final String area;

  void notice(String text) => _add(JournalLevel.notice, text);
  void error(String text) => _add(JournalLevel.error, text);

  void _add(JournalLevel level, String text) {
    if (kDebugMode) debugPrint('[$area] $text');
    Journal.shared?.add(level, area, text);
  }
}
