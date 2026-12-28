import '../core/json.dart';

/// Файл внутри раздачи.
typedef TorrentFile = ({int index, String name, int size});

/// Одна раздача: что внутри и сколько уже скачано.
class Torrent {
  Torrent(this.id, this.name, this.files, {this.order = 0});

  /// Ответ движка на новую раздачу и на вопрос о старой устроены одинаково.
  factory Torrent.read(Json details, {int order = 0}) =>
      Torrent(details['info_hash'].string ?? '', details['name'].string ?? 'Раздача', [
        for (final (index, file) in (details['files'].list).indexed)
          (index: index, name: file['name'].string ?? '', size: file['length'].integer ?? 0),
      ], order: order);

  static const _kinds = {'mkv', 'mp4', 'avi', 'm4v', 'mov', 'ts', 'm2ts', 'webm', 'mpg', 'mpeg', 'flv'};

  static bool isFilm(String name) => _kinds.contains(name.split('.').last.toLowerCase());

  /// Отпечаток раздачи: у одной и той же он одинаков везде и всегда.
  final String id;
  final String name;

  /// Какой по счёту её добавили.
  final int order;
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
