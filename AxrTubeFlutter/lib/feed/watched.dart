/// Сколько ролика уже просмотрено: доля для полоски и подпись в минутах.
/// Верим только записям телефона: процент от YouTube на разных страницах приходит разным.
class Watched {
  const Watched(this.fraction, this.length);

  static const finished = 0.95;

  /// Последние секунды тоже считаются концом.
  static bool isEnd(Duration position, Duration length) =>
      length > Duration.zero && (position >= length * finished || position >= length - const Duration(seconds: 10));

  final double fraction;
  final Duration length;

  bool get isFinished => fraction >= finished;

  /// Для места рядом с длительностью: «16 из 24 мин».
  String get label {
    if (isFinished) return 'Просмотрено';
    if (length.inSeconds < 60) return '${(fraction * 100).floor()} %';
    final minutes = length.inSeconds / 60;
    return '${(fraction * minutes).floor().clamp(1, 100000)} из ${minutes.round()} мин';
  }
}
