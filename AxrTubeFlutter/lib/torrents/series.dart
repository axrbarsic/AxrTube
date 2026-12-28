import '../player/places.dart';
import 'episode.dart';
import 'torrent.dart';

/// Серии раздачи и то, что из них уже видели.
class Series {
  Series(this.all, this._places);

  final List<Episode> all;
  final Places _places;
  final _ids = <int, String>{};

  /// Узнаёт номера, под которыми приложение помнит просмотр.
  Future<void> meet(Future<String> Function(TorrentFile file) idOf) async {
    for (final episode in all) {
      _ids[episode.file.index] = await idOf(episode.file);
    }
  }

  String? idOf(Episode episode) => _ids[episode.file.index];

  /// `null` — в этой раздаче сезона у серии нет.
  late final List<int?> seasons = {for (final episode in all) episode.season}.toList();

  List<Episode> of(int? season) => [
    for (final episode in all)
      if (episode.season == season) episode,
  ];

  /// По номеру серии или по словам из названия.
  List<Episode> find(String text) {
    final wanted = text.trim().toLowerCase(), number = int.tryParse(wanted);
    if (number != null) {
      final exact = all.where((episode) => episode.number == number).toList();
      if (exact.isNotEmpty) return exact;
    }
    return [
      for (final episode in all)
        if (episode.title.toLowerCase().contains(wanted) || episode.file.name.toLowerCase().contains(wanted)) episode,
    ];
  }

  /// Сколько просмотрено, от 0 до 1; `null` — не начинали.
  double? watched(Episode episode) {
    final id = idOf(episode);
    if (id == null) return null;
    if (_places.isFinished(id)) return 1;
    // Длину серии плеер узнаёт, только открыв её: пока её нет, хватит и того, что серию начали.
    return _places[id] > Duration.zero ? _begun : null;
  }

  static const _begun = 0.5;

  bool get isStarted => all.any((episode) => watched(episode) != null);

  /// Недосмотренная последняя или та, что идёт за последней просмотренной.
  Episode get next {
    final last = all.lastIndexWhere((episode) => watched(episode) != null);
    if (last < 0) return all.first;
    return watched(all[last]) == 1 && last + 1 < all.length ? all[last + 1] : all[last];
  }
}
