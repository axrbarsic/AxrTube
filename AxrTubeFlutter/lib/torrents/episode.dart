import 'torrent.dart';

/// Серия, узнанная по имени файла: «S02E05», «2x05», «Сезон 2/05. Название», «Серия 5».
class Episode {
  const Episode(this.file, {required this.title, this.season, this.number});

  final TorrentFile file;
  final int? season, number;

  /// Название без номера и технических слов; пустое, если его нет.
  final String title;

  static final _both = [
    RegExp(r'(?<![a-zа-я0-9])s(\d{1,2})[ ._-]*e(\d{1,4})', caseSensitive: false),
    RegExp(r'(?<!\d)(\d{1,2})[xх](\d{2,3})(?!\d)', caseSensitive: false),
    RegExp(r'(\d{1,2})[ ._-]*сезон[ ._-]*(\d{1,4})[ ._-]*сери', caseSensitive: false),
    RegExp(r'сезон[ ._-]*(\d{1,2})[ ,._-]*сери[яи][ ._-]*(\d{1,4})', caseSensitive: false),
  ];
  static final _numbers = [
    RegExp(r'(?<![a-zа-я])(?:episode|серия|выпуск|часть|ep|e)[ ._-]*(\d{1,4})(?!\d)', caseSensitive: false),
    RegExp(r'(?<!\d)(\d{1,4})[ ._-]*(?:-?я[ ._-]*)?(?:серия|выпуск|часть)', caseSensitive: false),
    RegExp(r'^\W*(\d{1,4})(?=\D|$)'),
    RegExp(r'[ _.]-[ _.](\d{1,4})(?=\D|$)'),
    RegExp(r'[\[( ._](\d{1,4})(?=[\]) ._]|$)'),
  ];
  static final _seasons = [
    RegExp(r'(?:season|сезон)[ ._-]*(\d{1,2})', caseSensitive: false),
    RegExp(r'(\d{1,2})[ ._-]*(?:-?й[ ._-]*)?(?:season|сезон)', caseSensitive: false),
    RegExp(r'(?<![a-zа-я0-9])s(\d{1,2})(?!\d)', caseSensitive: false),
  ];

  /// С этих слов начинается описание качества, а не названия.
  static final _noise = RegExp(
    r'[ ._\-\[(]*(?<![a-zа-я0-9])(?:480|576|720|1080|2160)[pi]?(?![0-9])|'
    r'[ ._\-\[(]*(?<![a-zа-я])(?:web|web-?dl|web-?rip|hdtv(?:rip)?|bd-?rip|dvd-?rip|blu-?ray|hdrip|x26[45]|h[ .]?26[45]|hevc|avc|uhd|4k)(?![a-zа-я])',
    caseSensitive: false,
  );

  /// Все серии раздачи по порядку.
  static List<Episode> read(List<TorrentFile> files) {
    final all = [for (final file in files) _of(file, files.length > 1)];
    return all..sort(_order);
  }

  static Episode _of(TorrentFile file, bool isMany) {
    final end = file.name.lastIndexOf('.'), bare = end > 0 ? file.name.substring(0, end) : file.name;
    final cut = _noise.firstMatch(bare)?.start ?? bare.length, name = cut > 0 ? bare.substring(0, cut) : bare;
    if (!isMany) return Episode(file, title: _clean(name));
    final folder = _first(_seasons, file.folder.split('/').last) ?? _first(_seasons, file.folder);
    for (final pattern in _both) {
      if (pattern.firstMatch(name) case final found?) {
        return Episode(
          file,
          season: int.parse(found[1]!),
          number: int.parse(found[2]!),
          title: _clean(name.substring(found.end)),
        );
      }
    }
    for (final pattern in _numbers) {
      final found = pattern.firstMatch(name), number = int.tryParse(found?[1] ?? '');
      // Год в названии номером серии не бывает.
      if (found == null || number == null || number >= 1900 && number < 2100) continue;
      return Episode(
        file,
        season: folder ?? _first(_seasons, name),
        number: number,
        title: _clean(name.substring(found.end)),
      );
    }
    return Episode(file, season: folder, title: _clean(name));
  }

  static int? _first(List<RegExp> patterns, String text) {
    for (final pattern in patterns) {
      if (pattern.firstMatch(text)?[1] case final found?) return int.parse(found);
    }
    return null;
  }

  static String _clean(String text) =>
      text.replaceAll(RegExp('[._]+'), ' ').replaceAll(RegExp(r'^[\s\-–—,:)\]]+|[\s\-–—,:(\[]+$'), '').trim();

  static int _order(Episode one, Episode other) {
    // Без сезона — фильмы и особые выпуски: они в конце.
    final season = (one.season ?? 999).compareTo(other.season ?? 999);
    if (season != 0) return season;
    if (one.season == null && one.file.folder != other.file.folder) {
      return compareNames(one.file.folder, other.file.folder);
    }
    final number = (one.number ?? 9999).compareTo(other.number ?? 9999);
    return number != 0 ? number : compareNames(one.file.name, other.file.name);
  }

  /// «Серия 2» раньше «Серии 10».
  static int compareNames(String one, String other) {
    final parts = RegExp(r'\d+|\D+'), left = parts.allMatches(one.toLowerCase()).map((found) => found[0]!).toList();
    final right = parts.allMatches(other.toLowerCase()).map((found) => found[0]!).toList();
    for (var index = 0; index < left.length && index < right.length; index++) {
      final a = BigInt.tryParse(left[index]), b = BigInt.tryParse(right[index]);
      final order = a != null && b != null ? a.compareTo(b) : left[index].compareTo(right[index]);
      if (order != 0) return order;
    }
    return left.length.compareTo(right.length);
  }

  /// «Серия 5» или имя файла.
  String get label => number == null ? (title.isEmpty ? file.name : title) : 'Серия $number';
}
