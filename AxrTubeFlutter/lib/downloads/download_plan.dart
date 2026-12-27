import 'dart:io';

import '../core/calm.dart';
import '../core/saved_map.dart';
import '../feed/video.dart';

typedef PlannedVideo = ({Video video, bool isFresh, bool withPicture});

/// Очередь закачек на диске: переживает закрытие приложения.
class DownloadPlan {
  DownloadPlan(Directory folder, Calm calm) : memory = SavedMap(File('${folder.path}/queue.plan'), calm: calm);

  final SavedMap memory;

  List<PlannedVideo> read() {
    Set<Object?> ids(String name) => switch (memory[name]) {
      final List<Object?> ids => ids.toSet(),
      _ => const {},
    };
    final fresh = ids('fresh'), films = ids('films');
    return [
      if (memory['videos'] case final List<Object?> videos)
        for (final map in videos.whereType<Map<String, Object?>>())
          (video: Video.fromMap(map), isFresh: fresh.contains(map['id']), withPicture: films.contains(map['id'])),
    ];
  }

  void keep(List<Video> videos, {required Set<String> fresh, required Set<String> films}) => memory.addAll({
    'films': films.toList(),
    'fresh': fresh.toList(),
    'videos': [for (final video in videos) video.toMap()],
  });
}

/// Ролик, который качается сейчас.
class Loading {
  Loading(this.video);

  final Video video;
  double part = 0;
  int speed = 0;
}
