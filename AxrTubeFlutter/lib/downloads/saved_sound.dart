import 'dart:convert';
import 'dart:io';

import '../feed/video.dart';
import '../transcript/web_vtt.dart';
import '../youtube/client_profile.dart';
import '../youtube/player_info.dart';
import '../youtube/source_resolver.dart';

/// Скачанный звук: сам файл, сведения о ролике и, если были, субтитры.
class SavedSound {
  const SavedSound({
    required this.video,
    required this.file,
    required this.size,
    required this.savedAt,
    this.captions,
    this.isFresh = false,
  });

  final Video video;
  final File file;
  final int size;
  final DateTime savedAt;

  /// Новинка, скачанная самим приложением: прослушанная и старая удаляется.
  final bool isFresh;

  /// Текст WebVTT.
  final File? captions;

  List<Cue> readCues() => captions == null ? const [] : WebVtt.read(captions!.readAsStringSync());

  /// Источник для плеера: файл с диска вместо адреса YouTube.
  PlayableSource get source => PlayableSource(
    info: PlayerInfo(
      videoId: video.id,
      title: video.title,
      channel: video.channel,
      duration: video.duration ?? Duration.zero,
      isLive: false,
      hls: null,
      formats: const [],
    ),
    url: file.uri,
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
    return SavedSound(video: video, file: file, size: size, savedAt: savedAt, captions: captions);
  }

  /// Запись появляется последней, поэтому недокачанный файл готовым не считается.
  static SavedSound? read(File note) {
    try {
      final map = jsonDecode(note.readAsStringSync()) as Map<String, Object?>;
      final folder = note.parent.path, id = map['id']! as String;
      final file = File('$folder/${map['file']}'), captions = File('$folder/$id.vtt');
      final size = map['size']! as int;
      if (!file.existsSync() || file.lengthSync() != size) return null;
      return SavedSound(
        video: Video.fromMap(map),
        file: file,
        size: size,
        savedAt: DateTime.fromMillisecondsSinceEpoch(map['savedAt']! as int),
        captions: captions.existsSync() ? captions : null,
        isFresh: map['fresh'] == true,
      );
    } on Object {
      return null; // чужой или испорченный файл
    }
  }
}
