import 'dart:io';

import 'saved_sound.dart';

/// Готовые ролики на диске.
class SoundShelf {
  SoundShelf(this._folder) {
    _folder.createSync(recursive: true);
    for (final note in _folder.listSync().whereType<File>().where((file) => file.path.endsWith('.json'))) {
      final sound = SavedSound.read(note);
      if (sound != null) _saved[sound.video.id] = sound;
    }
  }

  final Directory _folder;
  final _saved = <String, SavedSound>{};

  /// Последние скачанные сверху.
  List<SavedSound> get all => _saved.values.toList()..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  Iterable<String> get ids => _saved.keys;
  int get size => _saved.values.fold(0, (sum, sound) => sum + sound.size);
  SavedSound? operator [](String videoId) => _saved[videoId];
  void operator []=(String videoId, SavedSound sound) => _saved[videoId] = sound;

  /// `false`, если такого ролика и не было.
  bool remove(String videoId) {
    final sound = _saved.remove(videoId);
    if (sound == null) return false;
    // Сначала запись: файл без неё готовым уже не считается.
    for (final file in [File('${_folder.path}/$videoId.json'), sound.file, ?sound.film, ?sound.captions]) {
      if (file.existsSync()) file.deleteSync();
    }
    return true;
  }

  /// Убирает начатое, к которому уже не вернёмся.
  void dropParts({required Set<String> except}) {
    for (final file in _folder.listSync().whereType<File>().where((file) => file.path.contains('.part'))) {
      if (!except.contains(file.uri.pathSegments.last.split('.').first)) file.deleteSync();
    }
  }
}
