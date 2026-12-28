import '../feed/video.dart';

/// Фильм из файла, а не ролик YouTube: спрашивать о нём YouTube нельзя, имя файла никуда не уходит.
bool isCinema(String? id) => id != null && id.startsWith(CinemaFile.mark);

/// Файл, который выбрал человек. Сам он остаётся на своём месте.
class CinemaFile {
  const CinemaFile({required this.id, required this.uri, required this.name, required this.size, this.duration});

  static const mark = 'film-';

  /// Номер зависит от имени и размера: выбрали тот же файл — продолжится с того же места.
  static Future<CinemaFile> of(Map<Object?, Object?> about, Future<String> Function(String text) hash) async {
    final name = about['name']! as String, size = about['size']! as int, code = await hash('$name|$size');
    return CinemaFile(
      id: '$mark${code.length > 16 ? code.substring(0, 16) : code}',
      uri: about['uri']! as String,
      name: name,
      size: size,
      duration: switch (about['duration']) {
        final int value => Duration(milliseconds: value),
        _ => null,
      },
    );
  }

  static CinemaFile? read(String id, Object? map) => switch (map) {
    {'uri': final String uri, 'name': final String name, 'size': final int size} => CinemaFile(
      id: id,
      uri: uri,
      name: name,
      size: size,
      duration: switch (map['duration']) {
        final int value => Duration(milliseconds: value),
        _ => null,
      },
    ),
    _ => null,
  };

  final String id, uri, name;
  final int size;
  final Duration? duration;

  Map<String, Object?> toMap() => {'uri': uri, 'name': name, 'size': size, 'duration': duration?.inMilliseconds};

  /// «Film.Name.2024.mkv» читается как «Film Name 2024».
  String get title => titleOf(name);

  static String titleOf(String name) {
    final end = name.lastIndexOf('.'), bare = end > 0 && name.length - end <= 5 ? name.substring(0, end) : name;
    return bare.contains(' ') ? bare : bare.replaceAll(RegExp('[._]+'), ' ').trim();
  }

  Video get video => Video(id: id, title: title, channel: 'Фильм', duration: duration);
}
