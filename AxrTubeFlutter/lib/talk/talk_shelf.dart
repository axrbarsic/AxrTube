import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../journal/journal.dart';
import 'remark.dart';
import 'talk_options.dart';

/// Сохранённый разговор.
class TalkTale {
  TalkTale(this.folder, this.mode, this.began, this.remarks);

  final Directory folder;
  final TalkMode mode;
  final DateTime began;
  final List<Remark> remarks;

  String get title => remarks.isEmpty ? '' : remarks.first.translation;
  File recordOf(Remark remark) => File('${folder.path}/${remark.record}');

  /// Весь разговор обычным текстом.
  String get text => [
    for (final remark in remarks)
      for (final part in remark.parts)
        [
          '${part.who == null ? '' : 'Голос ${part.who! + 1}: '}${part.text}',
          if (!remark.isNative) ?part.translated,
        ].join('\n'),
  ].join('\n\n');
}

/// История переводчика: каждый разговор в своей папке.
class TalkShelf extends ChangeNotifier {
  TalkShelf(this._folder);

  static const _log = AppLog('Talk');

  final Directory _folder;
  TalkTale? _open;
  Timer? _later;

  /// Начинает запись. Пустой разговор на диск не попадает.
  TalkTale begin(TalkMode mode) {
    save();
    final now = DateTime.now();
    return _open = TalkTale(Directory('${_folder.path}/${now.millisecondsSinceEpoch}'), mode, now, []);
  }

  /// Разговор поменялся. Пишем не на каждое слово.
  void touch() => _later ??= Timer(const Duration(seconds: 2), save);

  void save() {
    _later?.cancel();
    _later = null;
    final tale = _open;
    if (tale == null || tale.remarks.isEmpty) return;
    try {
      tale.folder.createSync(recursive: true);
      final file = File('${tale.folder.path}/talk.json'), fresh = File('${file.path}.new');
      fresh
        ..writeAsStringSync(
          jsonEncode({
            'mode': tale.mode.name,
            'began': tale.began.millisecondsSinceEpoch,
            'remarks': [for (final remark in tale.remarks) remark.json],
          }),
          flush: true,
        )
        ..renameSync(file.path);
    } on FileSystemException catch (error) {
      _log.error('разговор не сохранился: $error');
    }
    notifyListeners();
  }

  /// Новые сверху.
  List<TalkTale> get all {
    if (!_folder.existsSync()) return [];
    final folders = _folder.listSync().whereType<Directory>().toList()
      ..sort((one, two) => two.path.compareTo(one.path));
    return [for (final folder in folders) ?_read(folder)];
  }

  static TalkTale? _read(Directory folder) {
    try {
      final about = jsonDecode(File('${folder.path}/talk.json').readAsStringSync()) as Map<String, Object?>;
      return TalkTale(
        folder,
        TalkMode.values.byName(about['mode']! as String),
        DateTime.fromMillisecondsSinceEpoch(about['began']! as int),
        [for (final (index, one) in (about['remarks']! as List).indexed) Remark.of(index, (one as Map).cast())],
      );
    } on Object catch (error) {
      _log.error('разговор не читается: $error');
      return null;
    }
  }

  void remove(TalkTale tale) {
    if (_open?.folder.path == tale.folder.path) _open = null;
    if (tale.folder.existsSync()) tale.folder.deleteSync(recursive: true);
    notifyListeners();
  }

  void clear() {
    _later?.cancel();
    _later = null;
    _open = null;
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    notifyListeners();
  }

  @override
  void dispose() {
    save();
    super.dispose();
  }
}
