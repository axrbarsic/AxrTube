import '../dub/voices.dart';

/// Раздаёт голоса людям: мужчинам мужские, женщинам женские, одинаковых по возможности нет.
class Troupe {
  Troupe(this._favourite);

  final int _favourite;
  final _voices = <int, int>{};

  /// Голос дали, не зная высоты: её ещё можно уточнить.
  final _guessed = <int>{};

  int voiceOf(int who, int? height) {
    final known = _voices[who];
    if (known != null && (height == null || !_guessed.contains(who))) return known;
    height == null ? _guessed.add(who) : _guessed.remove(who);
    if (known != null && height != null && Voices.isWoman(known) == height >= Voices.border) return known;
    _voices.remove(who);
    return _voices[who] = Voices.near(height, taken: _voices.values, favourite: _favourite);
  }
}
