import 'dart:io';

/// Готовые видео. Имя файла и есть название.
class TaleShelf {
  TaleShelf(this._folder);

  final Directory _folder;

  /// Черновик звука: после сборки не нужен.
  File get sound => File('${_folder.path}/sound.pcm');
  File get draft => File('${_folder.path}/draft.mp4');

  List<File> get all {
    if (!_folder.existsSync()) return const [];
    final films = [
      for (final file in _folder.listSync().whereType<File>())
        if (file.path.endsWith('.mp4') && file.path != draft.path) file,
    ];
    final times = {for (final film in films) film.path: film.lastModifiedSync()};
    return films..sort((a, b) => times[b.path]!.compareTo(times[a.path]!));
  }

  static String title(File film) => film.uri.pathSegments.last.replaceFirst(RegExp(r'\.mp4$'), '');

  void prepare() {
    _folder.createSync(recursive: true);
    sweep();
  }

  void sweep() {
    for (final file in [sound, draft]) {
      if (file.existsSync()) file.deleteSync();
    }
  }

  /// Черновик готов: даём ему имя по первым словам текста.
  File accept(String text) {
    final clean = text.replaceAll(RegExp(r'[^\p{L}\p{N}\p{M} ,!-]+', unicode: true), ' ').split(RegExp(r'\s+'));
    var name = '';
    for (final word in clean.where((word) => word.isNotEmpty)) {
      if (name.length + word.length > 40) break;
      name = name.isEmpty ? word : '$name $word';
    }
    name = name.replaceFirst(RegExp(r'[\s,-]+$'), '');
    if (name.isEmpty) name = 'Видео';
    var place = File('${_folder.path}/$name.mp4');
    for (var number = 2; place.existsSync(); number++) {
      place = File('${_folder.path}/$name $number.mp4');
    }
    return draft.renameSync(place.path);
  }
}
