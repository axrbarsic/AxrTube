import 'dart:async';
import 'dart:io';

import '../crowd/crowd.dart';
import '../crowd/room.dart';
import '../crowd/troupe.dart';
import '../journal/journal.dart';
import 'dub_link.dart';
import 'phrases.dart';

/// Узнаёт, кто какую фразу ролика говорит, и даёт каждому свой голос.
class DubCast {
  DubCast(this._id, this._crowd, this._link, int favourite) : _troupe = Troupe(favourite);

  static const _log = AppLog('Dub');

  final String _id;
  final Crowd _crowd;
  final DubLink _link;
  final Troupe _troupe;
  final _phrases = <Phrase>[];
  final _voices = <int>[];
  Room? _room;
  Duration _sure = Duration.zero;
  bool _isOn = true, _isOver = false, _isClosed = true, _hasBegun = false;

  /// Голоса, о которых ещё не рассказали.
  final _fresh = <int, int>{};

  /// Ещё фразы ролика; [close] — больше не будет.
  void more(List<Phrase> phrases) {
    _phrases.addAll(phrases);
    _look();
  }

  /// Фразы ещё будут прибавляться.
  void open() => _isClosed = false;

  /// Голос ролика начал работу и готов слушать, кому что говорить.
  void begin() {
    _hasBegun = true;
    _tell();
  }

  void close() {
    _isClosed = true;
    _look();
    _tell();
  }

  Future<void> run(File? sound) async {
    if (sound != null && _isOn) {
      final clock = Stopwatch()..start();
      var isWhole = false;
      try {
        isWhole = await _crowd.hear(_id, sound, (room, sure) {
          _room = room;
          _sure = sure;
          _look();
        });
      } on Exception catch (error) {
        _log.error('[dub] $_id: голоса не различил: $error');
      }
      final count = _room?.people.length ?? 0;
      if (_isOn) {
        _log.notice('[dub] $_id: людей $count, ${isWhole ? 'весь ролик' : 'часть'} за ${clock.elapsed.inSeconds} с');
      }
    }
    _isOver = true;
    _look();
    _tell();
  }

  void _look() {
    final room = _room;
    while (room != null && _voices.length < _phrases.length) {
      final phrase = _phrases[_voices.length];
      if (phrase.end > _sure) break;
      final who = room.speaker(phrase.start, phrase.end);
      // Голоса не слышно — фраза того, кто говорил перед ней.
      final voice = who == null ? _voices.lastOrNull : _troupe.voiceOf(who, room.heightOf(who));
      _voices.add(voice ?? _troupe.voiceOf(0, room.heightOf(0)));
      _fresh[_voices.length - 1] = _voices.last;
    }
    if (_fresh.isNotEmpty) _tell();
  }

  /// Рассказывает голосу всё новое. Пока он не начал, новости ждут его здесь.
  void _tell() {
    if (!_isOn || !_hasBegun) return;
    unawaited(_link.cast(_id, {..._fresh}, isWhole: _isOver && _isClosed));
    _fresh.clear();
  }

  void stop() {
    _isOn = false;
    _crowd.stop();
  }
}
