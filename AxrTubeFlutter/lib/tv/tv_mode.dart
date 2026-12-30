import 'dart:async';

import '../cinema/cinema_file.dart';
import '../journal/journal.dart';
import '../player/playback.dart';
import '../settings/settings.dart';
import '../transcript/transcripts.dart';
import '../transcript/web_vtt.dart';
import 'tv_effects.dart';
import 'tv_player.dart';

/// Боевой режим телефона на телевизоре: там тоже остаётся один звук, а на экране бежит та же стенограмма.
/// Текст телефон отдаёт готовым: два одинаковых вопроса из одного дома YouTube принял бы за бота.
class TvMode {
  TvMode(this._tv, this._playback, this._transcripts) {
    _tv.mode = () => of(_playback.settings);
    _tv.addListener(_look);
    _playback.addListener(_look);
    _playback.state.addListener(_look);
    _transcripts.renewed.listen((id) {
      if (id == _told) _told = null;
      _look();
    });
  }

  static const _log = AppLog('TV'), _again = Duration(seconds: 3);

  final TvPlayer _tv;
  final Playback _playback;
  final Transcripts _transcripts;
  final _asked = Stopwatch();

  /// Чей текст у телевизора уже есть.
  String? _told;

  /// Сколько раз вид уже меняли пультом.
  int? _turns;

  static Map<String, Object?> of(Settings settings) => {
    'combat': settings.combatMode,
    'words': settings.transcriptStyle.name,
    'scope': settings.scopeStyle.name,
    'isScope': settings.scopeOnTv,
    'matrix': settings.appearance == Appearance.matrix,
  };

  void _look() {
    if (!_tv.isOn) {
      _told = null;
      _turns = null;
      return;
    }
    final there = _tv.shownMode, video = _tv.shown;
    // Прежняя версия на телевизоре режимов не знает: не спрашиваем.
    if (there == null || video == null) return;
    // Вид сменили пультом: телефон берёт его себе, а не возвращает прежний.
    final turns = there['turns'], isTurned = turns is int && _turns != null && turns > _turns!;
    _turns = turns is int ? turns : null;
    if (isTurned) TvEffects.take(_playback.settings, there);
    // О чём прежняя версия телевизора не говорит, того она и не умеет.
    final wanted = of(_playback.settings);
    final isSame = wanted.entries.every((one) => !there.containsKey(one.key) || there[one.key] == one.value);
    if (!isSame && (!_asked.isRunning || _asked.elapsed > _again || _last != '$wanted')) {
      _last = '$wanted';
      _asked
        ..reset()
        ..start();
      _log.notice('[tv] режим: ${wanted['combat'] == true ? 'только звук' : 'видео'}');
      unawaited(_tv.ask({'do': 'mode', ...wanted}));
    }
    final id = video.id;
    if (_playback.settings.combatMode && id == _playback.current?.id && id != _told && !isCinema(id)) {
      _told = id;
      unawaited(_tell(id));
    }
  }

  String _last = '';

  Future<void> _tell(String id) async {
    List<Cue> cues;
    try {
      cues = await _transcripts.of(id);
    } on Exception {
      // Пустой ответ тоже ответ: телевизору спрашивать самому незачем.
      cues = const [];
    }
    if (_told != id) return;
    try {
      await _tv.whisper({'do': 'words', 'id': id, 'cues': pack(cues)});
    } on Exception catch (error) {
      _log.notice('[tv] текст не ушёл: $error');
    }
  }

  static List<Object?> pack(List<Cue> cues) => [
    for (final one in cues)
      [
        one.start.inMilliseconds,
        one.end.inMilliseconds,
        one.shownAt.inMilliseconds,
        one.text,
        [for (final word in one.wordStarts ?? const <Duration>[]) word.inMilliseconds],
      ],
  ];

  static List<Cue> unpack(Object? list) => [
    for (final one in list is List ? list : const <Object?>[])
      if (one case [final int start, final int end, final int shown, final String text, final List<Object?> words])
        Cue(
          start: Duration(milliseconds: start),
          end: Duration(milliseconds: end),
          shownAt: Duration(milliseconds: shown),
          text: text,
          wordStarts: words.isEmpty ? null : [for (final word in words.whereType<int>()) Duration(milliseconds: word)],
        ),
  ];
}
