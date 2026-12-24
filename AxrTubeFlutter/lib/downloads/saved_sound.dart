import 'dart:convert';
import 'dart:io';

import '../feed/video.dart';
import '../transcript/web_vtt.dart';

/// Скачанный звук: сам файл, сведения о ролике и, если были, субтитры.
class SavedSound {
  const SavedSound({required this.video, required this.file, required this.size, required this.savedAt, this.captions});

  final Video video;
  final File file;
  final int size;
  final DateTime savedAt;

  /// Текст WebVTT.
  final File? captions;

  List<Cue> readCues() => captions == null ? const [] : WebVtt.read(captions!.readAsStringSync());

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
      );
    } on Object {
      return null; // чужой или испорченный файл
    }
  }
}
