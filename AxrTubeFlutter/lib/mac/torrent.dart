import '../core/json.dart';

/// Файл внутри раздачи.
typedef TorrentFile = ({int index, String name, int size});

/// Одна раздача: что внутри и сколько уже скачано.
class Torrent {
  Torrent(this.id, this.name, this.folder, this.files);

  /// Ответ движка на новую раздачу и на вопрос о старой устроены одинаково.
  factory Torrent.read(int id, Json details, String? folder) =>
      Torrent(id, details['name'].string ?? 'Раздача', folder, [
        for (final (index, file) in (details['files'].list).indexed)
          (index: index, name: file['name'].string ?? '', size: file['length'].integer ?? 0),
      ]);

  static const _kinds = {'mkv', 'mp4', 'avi', 'm4v', 'mov', 'ts', 'm2ts', 'webm', 'mpg', 'mpeg', 'flv'};

  static bool isFilm(String name) => _kinds.contains(name.split('.').last.toLowerCase());

  final int id;
  final String name;
  final String? folder;
  final List<TorrentFile> files;

  /// Что из этого можно смотреть, по порядку серий. Короткие пробники в стороне.
  late final List<TorrentFile> films = () {
    final all = files.where((file) => isFilm(file.name)).toList();
    final biggest = all.fold(0, (most, file) => file.size > most ? file.size : most);
    return all.where((file) => file.size * 10 > biggest).toList()
      ..sort((one, other) => one.name.toLowerCase().compareTo(other.name.toLowerCase()));
  }();

  /// Байт скачано по каждому файлу.
  List<int> done = const [];
  double speed = 0;
  int peers = 0;
  bool isLive = false;
  String? problem;

  double partOf(TorrentFile file) =>
      file.size == 0 || file.index >= done.length ? 0 : (done[file.index] / file.size).clamp(0, 1).toDouble();
}
