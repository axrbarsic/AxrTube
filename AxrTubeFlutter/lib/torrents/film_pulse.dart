import '../core/json.dart';

/// Что происходит с фильмом под капотом: кто раздаёт, как быстро идёт и какие куски уже есть.
class FilmPulse {
  const FilmPulse({
    this.peers = 0,
    this.tries = 0,
    this.speed = 0,
    this.part = 0,
    this.size = 0,
    this.got,
    this.piece = 0,
    this.have = const [],
    this.loading = const {},
    this.reading,
  });

  /// Сколько раздают прямо сейчас и до скольких ещё дозваниваемся.
  final int peers, tries;

  /// Байт в секунду по словам движка.
  final double speed;

  /// Доля файла, которая уже здесь, и его длина.
  final double part;
  final int size;

  /// Сколько всего пришло с начала работы: по нему скорость считается точнее.
  final int? got;

  /// Длина куска. Раздача отдаёт фильм только целыми кусками.
  final int piece;
  final List<bool> have;

  /// Куски в пути: номер и какая доля пришла.
  final Map<int, double> loading;

  /// Кусок, который читает или ждёт плеер.
  final int? reading;

  bool get isWhole => part >= 1;

  /// Пульс с другого устройства. Скорость там уже посчитана, поэтому счётчика [got] в рассказе нет.
  static FilmPulse? read(Object? map) {
    final news = Json(map);
    final part = news['part'].number, size = news['size'].integer;
    if (part == null || size == null) return null;
    final speed = news['speed'].number ?? 0;
    return FilmPulse(speed: speed.toDouble(), part: part.toDouble(), size: size).told(news);
  }

  Map<String, Object?> toMap({required double speed}) => {
    'peers': peers,
    'tries': tries,
    'speed': speed.round(),
    'part': part,
    'size': size,
    'piece': piece,
    'have': [for (final mark in have) mark ? '1' : '0'].join(),
    'loading': {for (final MapEntry(:key, :value) in loading.entries) '$key': (value * 100).round() / 100},
    'reading': reading,
  };

  /// Подробности от движка, который умеет их рассказывать.
  FilmPulse told(Json news) => FilmPulse(
    peers: news['peers'].integer ?? peers,
    tries: news['tries'].integer ?? tries,
    speed: speed,
    part: part,
    size: size,
    got: news['got'].integer,
    piece: news['piece'].integer ?? 0,
    have: [for (final mark in (news['have'].string ?? '').codeUnits) mark == 0x31],
    loading: {
      if (news['loading'].raw case final Map<Object?, Object?> loading)
        for (final MapEntry(:key, :value) in loading.entries)
          ?int.tryParse('$key'): (Json(value).number ?? 0).clamp(0, 1).toDouble(),
    },
    reading: news['reading'].integer,
  );

  /// Кусок, которого ждёт плеер, и какая его доля уже пришла; `null` — ждать нечего.
  ({int index, double part})? get wanted {
    final at = reading;
    if (at == null || at >= have.length || have[at]) return null;
    return (index: at, part: loading[at] ?? 0);
  }

  /// От места плеера и до конца дыр нет.
  bool get reachesEnd => reading != null && have.isNotEmpty && !have.skip(reading!).contains(false);

  /// Сколько байт подряд уже лежит впереди плеера.
  int get ahead {
    final at = reading;
    if (at == null) return 0;
    var end = at;
    while (end < have.length && have[end]) {
      end++;
    }
    return (end - at) * piece;
  }
}
