import 'dart:async';

import 'phrases.dart';

/// Переводит фразы по ходу ролика: сначала те, что скоро прозвучат, дальше — с запасом.
/// Ждать перевода всего ролика не надо, и недосмотренное зря не переводится.
class LiveTranslation {
  LiveTranslation(
    List<Phrase> phrases, {
    required this._translate,
    required this._place,
    required this._give,
    this._reach,
    this._isGrowing = false,
  }) : _phrases = [...phrases];

  static const _portion = 3, _late = Duration(seconds: 3);
  static const ahead = Duration(minutes: 5);
  static const _rest = Duration(seconds: 1);

  /// Дальше этого перевод не горит: пусть процессор достаётся голосу.
  static const _calm = Duration(minutes: 1);

  final List<Phrase> _phrases;
  final Future<List<String>?> Function(List<String> texts) _translate;
  final Duration Function() _place;

  /// Насколько вперёд перевод нужен сейчас; без подсказки — [ahead].
  final Duration Function()? _reach;
  final void Function(Map<int, String> fresh) _give;
  late final List<String?> _ready = List.filled(_phrases.length, null, growable: true);
  bool _isStopped = false;

  /// Ролик ещё слушают: фразы прибавятся.
  bool _isGrowing;

  void more(List<Phrase> phrases) {
    _ready.addAll(List.filled(phrases.length, null));
    _phrases.addAll(phrases);
  }

  /// Больше фраз не будет.
  void close() => _isGrowing = false;

  void stop() => _isStopped = true;

  /// Весь ролик по-русски, если его успели перевести целиком; `null` — остановили раньше.
  Future<List<Phrase>?> run() async {
    while (!_isStopped && (_isGrowing || _ready.contains(null))) {
      final next = _next(_place());
      if (next.isEmpty) {
        await Future<void>.delayed(_rest);
        continue;
      }
      final texts = await _translate([for (final index in next) _phrases[index].text]);
      if (_isStopped) return null;
      if (texts == null || texts.length != next.length) throw const FormatException('переводчик не ответил');
      final fresh = {for (final (order, index) in next.indexed) index: texts[order]};
      fresh.forEach((index, text) => _ready[index] = text);
      _give(fresh);
      if (_phrases[next.first].start > _place() + _calm) await Future<void>.delayed(_rest);
    }
    if (_isStopped) return null;
    return [
      for (final (index, phrase) in _phrases.indexed) (start: phrase.start, end: phrase.end, text: _ready[index]!),
    ];
  }

  List<int> _next(Duration place) {
    final edge = place + (_reach?.call() ?? ahead);
    return [
      for (final (index, phrase) in _phrases.indexed)
        if (_ready[index] == null && phrase.start > place - _late && phrase.start < edge) index,
    ].take(_portion).toList();
  }
}
