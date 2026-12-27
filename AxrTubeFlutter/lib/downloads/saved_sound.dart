import 'dart:convert';
import 'dart:io';

import '../feed/video.dart';
import '../transcript/web_vtt.dart';
import '../youtube/client_profile.dart';
import '../youtube/player_info.dart';
import '../youtube/source_resolver.dart';

/// Скачанный звук, а по просьбе и картинка: сами файлы, сведения о ролике и, если были, субтитры.
class SavedSound {
  const SavedSound({
    required this.video,
    required this.file,
    required this.size,
    required this.savedAt,
    this.captions,
    this.film,
    this.isFresh = false,
  });

  final Video video;
  final File file;

  /// Картинка без звука.
  final File? film;

  /// Вместе с картинкой.
  final int size;
  final DateTime savedAt;

  /// Новинка, скачанная самим приложением: прослушанная и старая удаляется.
  final bool isFresh;

  /// Текст WebVTT.
  final File? captions;

  List<Cue> readCues() => captions == null ? const [] : WebVtt.read(captions!.readAsStringSync());

  /// Источник для плеера: файл с диска вместо адреса YouTube.
  PlayableSource get source => _source(file.uri);

  PlayableSource? get filmSource => film == null ? null : _source(film!.uri, sound: file.uri);

  PlayableSource _source(Uri url, {Uri? sound}) => PlayableSource(
    info: PlayerInfo(
      videoId: video.id,
      title: video.title,
      channel: video.channel,
      duration: video.duration ?? Duration.zero,
      isLive: false,
      hls: null,
      formats: const [],
    ),
    url: url,
    sound: sound,
    agent: ClientProfile.web.agent,
    isHls: false,
  );

  /// То же, но уже по просьбе человека: само не удалится.
  SavedSound kept() {
    final note = File('${file.parent.path}/${video.id}.json');
    final map = jsonDecode(note.readAsStringSync()) as Map<String, Object?>;
    File('${note.path}.new')
      ..writeAsStringSync(jsonEncode({...map, 'fresh': false}), flush: true)
      ..renameSync(note.path);
    return SavedSound(video: video, file: file, size: size, savedAt: savedAt, captions: captions, film: film);
  }

  /// Кладёт скачанное на место.
  static SavedSound keep(
    Video video,
    Directory folder, {
    required File sound,
    required String type,
    required File? film,
    required bool isFresh,
  }) {
    final name = '${video.id}.$type', note = File('${folder.path}/${video.id}.json');
    final about = {
      ...video.toMap(),
      'file': name,
      'size': sound.lengthSync(),
      if (film != null) ...{'film': '${video.id}.film', 'filmSize': film.lengthSync()},
      'fresh': isFresh,
      'savedAt': DateTime.now().millisecondsSinceEpoch,
    };
    sound.renameSync('${folder.path}/$name');
    film?.renameSync('${folder.path}/${video.id}.film');
    File('${note.path}.new')
      ..writeAsStringSync(jsonEncode(about), flush: true)
      ..renameSync(note.path);
    return read(note) ?? (throw FileSystemException('Файл не сохранился', note.path));
  }

  /// Запись появляется последней, поэтому недокачанный файл готовым не считается.
  static SavedSound? read(File note) {
    try {
      final map = jsonDecode(note.readAsStringSync()) as Map<String, Object?>;
      final folder = note.parent.path, id = map['id']! as String;
      final file = File('$folder/${map['file']}'), captions = File('$folder/$id.vtt');
      final size = map['size']! as int, filmSize = map['filmSize'] as int? ?? 0;
      final film = map['film'] == null ? null : File('$folder/${map['film']}');
      if (!file.existsSync() || file.lengthSync() != size) return null;
      if (film != null && (!film.existsSync() || film.lengthSync() != filmSize)) return null;
      return SavedSound(
        video: Video.fromMap(map),
        file: file,
        film: film,
        size: size + filmSize,
        savedAt: DateTime.fromMillisecondsSinceEpoch(map['savedAt']! as int),
        captions: captions.existsSync() ? captions : null,
        isFresh: map['fresh'] == true,
      );
    } on Object {
      return null; // чужой или испорченный файл
    }
  }
}
