import 'tv_news.dart';

/// Кнопку нажали, а телевизор ещё не ответил: экран меняется сразу. Иначе человек жмёт второй раз и отменяет своё
/// же нажатие. Старый ответ телевизора просьбу не перебивает, но и ждём его недолго.
class TvWish {
  TvWish({this.patience = const Duration(seconds: 3)});

  static const _near = Duration(seconds: 3);

  final Duration patience;
  final _since = Stopwatch();
  bool? _plays;
  Duration? _place;

  void play({required bool isOn}) {
    _plays = isOn;
    _start();
  }

  void seek(Duration place) {
    _place = place;
    _start();
  }

  void _start() => _since
    ..reset()
    ..start();

  void forget() {
    _plays = null;
    _place = null;
  }

  /// Ответ телевизора с поправкой на то, о чём его только что попросили.
  TvNews over(TvNews news) {
    if (_since.elapsed > patience || news.video == null || news.isEnded || news.problem != null) forget();
    if (news.isPlaying == _plays) _plays = null;
    if (_place case final place? when (news.position - place).abs() < _near) _place = null;
    if (_plays == null && _place == null) return news;
    return news.change(isPlaying: _plays, position: _place == null ? null : _place! + _passed(news));
  }

  Duration _passed(TvNews news) => (_plays ?? news.isPlaying) && !news.isLoading ? _since.elapsed : Duration.zero;
}
