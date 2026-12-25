import 'dart:convert';
import 'dart:io';

import '../journal/journal.dart';
import 'video.dart';

/// Последние показанные ленты на диске. С ними приложение открывается сразу, а не ждёт ответа YouTube.
/// Ленты принадлежат вошедшему: при входе и выходе всё стирается, а опоздавшая запись
/// прошлого владельца отбрасывается по номеру [epoch].
class FeedShelf {
  FeedShelf(this._folder, {required this._isSignedIn});

  static const _limit = 60;

  final Directory _folder;
  final bool Function() _isSignedIn;
  int _epoch = 0;
  int get epoch => _epoch;

  File _file(String feed) => File('${_folder.path}/${_isSignedIn() ? 'account' : 'guest'}-$feed.json');

  List<Video> videos(String feed) {
    try {
      final list = jsonDecode(_file(feed).readAsStringSync()) as List<Object?>;
      return [for (final map in list.whereType<Map<String, Object?>>()) Video.fromMap(map)];
    } on Object {
      return const []; // ленты ещё не было или файл испорчен
    }
  }

  /// Пустая лента стирает прежнюю. [epoch] берётся до запроса к сети.
  void save(String feed, List<Video> videos, {required int epoch}) {
    if (epoch != _epoch) return;
    // Признак «фильм» не записывается, и фильмы прошли бы мимо переключателя; эфир к следующему разу кончится.
    final kept = videos.where((video) => !video.isMovie && !video.isLive && !video.isUpcoming).take(_limit);
    if (kept.isEmpty) return forget(feed);
    try {
      _folder.createSync(recursive: true);
      final file = _file(feed);
      File('${file.path}.new')
        ..writeAsStringSync(jsonEncode([for (final video in kept) video.toCard()]))
        ..renameSync(file.path);
    } on FileSystemException catch (error) {
      const AppLog('Feeds').notice('Лента не сохранена: $error');
    }
  }

  void forget(String feed) => _drop(_file(feed));

  void forgetEverything() {
    _epoch++;
    _drop(_folder);
  }

  void _drop(FileSystemEntity entity) {
    try {
      if (entity.existsSync()) entity.deleteSync(recursive: true);
    } on FileSystemException catch (error) {
      const AppLog('Feeds').notice('Старая лента не удалена: $error');
    }
  }
}
