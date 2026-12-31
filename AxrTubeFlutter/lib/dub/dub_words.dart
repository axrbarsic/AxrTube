import 'package:flutter/foundation.dart';

import '../transcript/web_vtt.dart';
import 'phrases.dart';

/// Когда голос скажет фразу: место в ролике.
typedef DubSlot = ({Duration start, Duration end});

/// Стенограмма того, что говорит наш голос: его слова и его время. Русская фраза длиннее исходной,
/// и по часам оригинала текст убегал бы вперёд. `null` — голос молчит, показываем обычную.
class DubWords extends ValueNotifier<({String id, List<Cue> cues})?> {
  DubWords() : super(null);

  /// Насколько вперёд показанное обязано совпадать с голосом. Дальше оно обновится само, когда подойдёт время:
  /// раскладывать весь текст заново каждую секунду дорого.
  static const _near = Duration(seconds: 12), _slack = Duration(milliseconds: 200);

  String? _id;
  List<Phrase> _phrases = const [];
  final _slots = <int, DubSlot>{};

  /// Что уже на экране: место и начало исходной фразы.
  final _shown = <int, DubSlot>{};

  void begin(String id, List<Phrase> phrases) {
    clear();
    _id = id;
    _phrases = [...phrases];
  }

  /// Дальше в ролике услышаны ещё фразы.
  void more(List<Phrase> phrases) => _phrases.addAll(phrases);

  void clear() {
    _id = null;
    _phrases = const [];
    _slots.clear();
    _shown.clear();
    value = null;
  }

  /// Готов перевод ещё нескольких фраз.
  void tell(Map<int, String> texts, Duration place) {
    for (final MapEntry(key: index, value: text) in texts.entries) {
      if (index < _phrases.length) {
        _phrases[index] = (start: _phrases[index].start, end: _phrases[index].end, text: text);
      }
    }
    _refresh(place);
  }

  /// Фразу прислал телефон. О тех, что до неё, здесь могут ещё ничего не знать.
  void put(int index, Phrase phrase, Duration place) {
    while (_phrases.length <= index) {
      _phrases.add((start: Duration.zero, end: Duration.zero, text: ''));
    }
    _phrases[index] = phrase;
    _refresh(place);
  }

  /// Голос сообщил своё расписание.
  void plan(Map<int, DubSlot> slots, Duration place) {
    if (slots.isEmpty) return;
    // Прежнее расписание впереди больше не верно: ролик могли перемотать.
    final first = slots.keys.reduce((a, b) => a < b ? a : b);
    _slots
      ..removeWhere((index, _) => index >= first)
      ..addAll(slots);
    _refresh(place);
  }

  /// Показать всё, что есть, целиком.
  void show() {
    final id = _id;
    if (id == null) return;
    final layout = _layout();
    if (layout.isEmpty) return;
    _shown
      ..clear()
      ..addAll(layout);
    value = (
      id: id,
      cues: [
        for (final MapEntry(key: index, value: slot) in layout.entries)
          Cue(start: slot.start, end: slot.end, text: _phrases[index].text),
      ],
    );
  }

  /// Куда перематывать по касанию: голос говорит фразу позже, чем она начинается в ролике.
  Duration origin(Duration place) {
    for (final MapEntry(key: index, value: slot) in _shown.entries) {
      if (place >= slot.start && place < slot.end) return _phrases[index].start;
    }
    return place;
  }

  void _refresh(Duration place) {
    final isStale = _layout().entries.any((one) {
      if (one.value.end < place || one.value.start > place + _near) return false;
      final shown = _shown[one.key];
      return shown == null ||
          (shown.start - one.value.start).abs() > _slack ||
          (shown.end - one.value.end).abs() > _slack;
    });
    if (isStale) show();
  }

  /// Фразы по порядку и без наложений. Чего голос ещё не готовил, стоит на своём месте в ролике;
  /// пропущенное голосом места не получает и не показывается.
  Map<int, DubSlot> _layout() {
    final result = <int, DubSlot>{};
    var limit = const Duration(days: 9);
    final limits = List.filled(_phrases.length, limit);
    for (var index = _phrases.length - 1; index >= 0; index--) {
      limits[index] = limit;
      if (_slots[index] case final slot?) limit = slot.start;
    }
    var free = Duration.zero;
    for (final (index, phrase) in _phrases.indexed) {
      if (phrase.text.isEmpty) continue;
      final slot = _slots[index], start = slot?.start ?? phrase.start, end = slot?.end ?? phrase.end;
      final from = start > free ? start : free, to = end < limits[index] ? end : limits[index];
      if (to <= from) continue;
      result[index] = (start: from, end: to);
      free = to;
    }
    return result;
  }
}
