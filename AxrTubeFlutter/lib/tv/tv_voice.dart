import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../dub/dub_link.dart';
import '../dub/dub_words.dart';
import '../dub/voice_piece.dart';
import '../journal/journal.dart';
import '../player/playback.dart';

/// Русский голос на телевизоре. Переводит и озвучивает телефон, а здесь фразы собираются из частей
/// и звучат по часам самого ролика.
class TvVoice {
  TvVoice(this._playback, this._mouth, {this._isPhoneHere = _always}) {
    _playback.addListener(_look);
  }

  /// Фраза в сжатом виде столько не весит: чужое не принимаем.
  static const _longest = 256 << 10, _most = 20000;
  static const _log = AppLog('Dub');

  /// Столько после последней фразы знак ещё горит: диктор мог просто помолчать.
  static const _quiet = Duration(seconds: 10);
  static bool _always() => true;

  final Playback _playback;
  final VoiceMouth _mouth;

  /// Стенограмма боевого режима идёт за голосом, как на телефоне.
  final words = DubWords();

  /// Для знака в углу экрана: `null` — перевода нет, `true` — голос прямо сейчас говорит.
  final talks = ValueNotifier<bool?>(null);

  /// Телефон замолчал посреди ролика: его приложение закрылось, и переводить больше некому.
  final isLost = ValueNotifier(false);
  final bool Function() _isPhoneHere;

  /// Где кончается последняя присланная фраза.
  Duration _end = Duration.zero;
  String? _id, _run;
  int _index = -1;
  bool _isMeasured = false;
  final _parts = BytesBuilder();

  void hear(DubNews news) {
    if (news.id != _id) return;
    if (news.error case final error?) return _log.error('${news.id}: голос телевизора: $error');
    final isDry = !news.talks && _playback.state.value.position > _end + _quiet;
    talks.value = isDry ? null : news.talks;
    if (isDry && !isLost.value && !_isPhoneHere()) {
      isLost.value = true;
      _log.notice('[dub] ${news.id}: голос кончился, телефон молчит');
    }
    words.plan(news.plan, _playback.state.value.position);
    if (_isMeasured || news.ratio == 0) return;
    _isMeasured = true;
    _log.notice(
      '[dub] ${news.id}: телевизор разбирает речь в ${news.ratio.toStringAsFixed(0)} раз быстрее, чем она звучит',
    );
  }

  /// `true` — принято; `false` — про этот голос здесь не помнят, телефону надо начать сначала; `null` — непонятно.
  Future<bool?> take(Map<String, Object?> order) async {
    if (order case {
      'run': final String run,
      'id': final String id,
      'index': final int index,
      'at': final int at,
      'end': final int end,
      'text': final String text,
      'size': final int size,
      'from': final int from,
      'data': final String data,
    } when index >= 0 && index < _most && size <= _longest) {
      if (run != _run) {
        if (order['begin'] != true || !await _begin(run, id)) return false;
      }
      if (from == 0) {
        _index = index;
        _parts.clear();
      }
      if (index != _index || from > _parts.length) return false;
      // Ответ потерялся в пути, и телефон прислал эту часть ещё раз.
      if (from < _parts.length) return true;
      try {
        _parts.add(base64Decode(data));
      } on FormatException {
        return null;
      }
      if (_parts.length < size) return true;
      final piece = (
        index: index,
        start: Duration(milliseconds: at),
        end: Duration(milliseconds: end),
        text: text,
        sound: _parts.toBytes(),
      );
      if (!await _mouth.give(id, piece)) {
        _forget();
        return false;
      }
      if (piece.end > _end) _end = piece.end;
      isLost.value = false;
      words.put(piece.index, (start: piece.start, end: piece.end, text: text), _playback.state.value.position);
      return true;
    }
    if (order['run'] != null) return null;
    stop();
    return true;
  }

  Future<bool> _begin(String run, String id) async {
    stop();
    if (_playback.current?.id != id || !await _mouth.listen(id)) return false;
    _log.notice('[dub] $id: голос присылает телефон');
    _run = run;
    _id = id;
    _isMeasured = false;
    talks.value = false;
    words.begin(id, const []);
    return true;
  }

  /// Ролик сменился, а телефон мог этого и не заметить.
  void _look() {
    if (_id != null && _playback.current?.id != _id) stop();
  }

  void stop() {
    if (_id == null) return;
    _forget();
    unawaited(_mouth.stop());
  }

  void _forget() {
    _id = _run = null;
    _end = Duration.zero;
    isLost.value = false;
    _index = -1;
    _parts.clear();
    talks.value = null;
    words.clear();
  }
}
