import '../core/json.dart';
import 'episode.dart';

/// Файл внутри раздачи. Папка — где он лежит в ней: у сериалов это обычно сезон.
typedef TorrentFile = ({int index, String name, String folder, int size});

/// Одна раздача: что внутри и сколько уже скачано.
class Torrent {
  Torrent(this.id, this.name, this.files, {this.order = 0});

  /// Ответ движка на новую раздачу и на вопрос о старой устроены одинаково.
  factory Torrent.read(Json details, {int order = 0}) =>
      Torrent(details['info_hash'].string ?? '', details['name'].string ?? 'Раздача', [
        for (final (index, file) in (details['files'].list).indexed)
          (
            index: index,
            name: file['name'].string?.split('/').last ?? '',
            folder: file['folder'].string ?? _folder(file['components'].list),
            size: file['length'].integer ?? 0,
          ),
      ], order: order)..wanted = wantedIn(details);

  static String _folder(List<Json> parts) =>
      [for (final part in parts.take(parts.isEmpty ? 0 : parts.length - 1)) ?part.string].join('/');

  /// Номера файлов, которые движку велено качать.
  static Set<int> wantedIn(Json details) => {
    for (final (index, file) in details['files'].list.indexed)
      if (file['included'].isTrue) index,
  };

  static const _kinds = {'mkv', 'mp4', 'avi', 'm4v', 'mov', 'ts', 'm2ts', 'webm', 'mpg', 'mpeg', 'flv'};

  static bool isFilm(String name) => _kinds.contains(name.split('.').last.toLowerCase());

  /// Отпечаток раздачи: у одной и той же он одинаков везде и всегда.
  final String id;
  final String name;

  /// Какой по счёту её добавили.
  final int order;
  final List<TorrentFile> files;

  /// Серии по порядку; у обычного фильма она одна.
  late final List<Episode> episodes = Episode.read(films);

  /// Что из этого можно смотреть. Короткие пробники в стороне.
  late final List<TorrentFile> films = () {
    final all = files.where((file) => isFilm(file.name)).toList();
    // Рядом с сериями бывает полнометражный фильм, поэтому малый размер сам по себе ещё не примета пробника.
    final real = all.where((file) => !_sample.hasMatch('${file.folder}/${file.name}')).toList();
    return [for (final episode in Episode.read(real.isEmpty ? all : real)) episode.file];
  }();

  static final _sample = RegExp(r'(^|[^a-zа-я])(sample|trailer|пробник|трейлер)([^a-zа-я]|$)', caseSensitive: false);

  /// Что велено качать.
  Set<int> wanted = {};

  /// Байт скачано по каждому файлу.
  List<int> done = const [];
  double speed = 0;
  int peers = 0;
  bool isLive = false;
  String? problem;

  bool isWhole(TorrentFile file) => partOf(file) >= 1;

  /// Велено качать, но ещё не всё.
  bool isLoading(TorrentFile file) => wanted.contains(file.index) && !isWhole(file);

  double partOf(TorrentFile file) =>
      file.size == 0 || file.index >= done.length ? 0 : (done[file.index] / file.size).clamp(0, 1).toDouble();
}
