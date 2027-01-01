import '../crowd/crowd.dart';
import '../dub/ears.dart';
import '../dub/interpreter.dart';
import '../dub/voice_pack.dart';
import '../stress/stress.dart';
import '../tale/tale_language.dart';
import 'talk_options.dart';

/// Слух, перевод, голос, ударения и кто говорит: всё это общее с роликами.
typedef TalkTools = ({Ears ears, Interpreter interpreter, VoicePack voice, Stress stress, Crowd crowd});

/// Что переводчику нужно скачать для выбранных языков.
class TalkPacks {
  TalkPacks(this._tools, this._options);

  final TalkTools _tools;
  Ears get ears => _tools.ears;
  Interpreter get interpreter => _tools.interpreter;
  VoicePack get voice => _tools.voice;
  Stress get stress => _tools.stress;
  Crowd get crowd => _tools.crowd;
  final TalkOptions _options;

  static final _names = {...taleLanguages, ...silentLanguages};

  /// Названия языков; сначала те, у которых есть голос.
  static String nameOf(String language) => switch (_names[language]) {
    final name? => name[0].toUpperCase() + name.substring(1),
    null => language,
  };

  /// Языки, которые телефон умеет и слышать, и переводить.
  late final Map<String, String> heard = {
    for (final language in _names.keys)
      if (ears.modelOf(language) != null && interpreter.known(language) != null) language: nameOf(language),
  };

  /// Все, на которые можно перевести.
  late final Map<String, String> written = {
    for (final language in _names.keys)
      if (interpreter.known(language) != null) language: nameOf(language),
  };

  bool canSay(String language) => taleLanguages.containsKey(language);

  /// Языки, которых ждём от говорящих. [only] — человек сам сказал, на каком будет говорить.
  List<String> spoken({String? only}) {
    if (only != null) return [only];
    if (_options.mode == TalkMode.pair) return {_options.mine, _options.other}.toList();
    if (_options.from != TalkOptions.auto) return [_options.from];
    // Английский и родной нужны почти всегда, остальные — какие уже скачаны. Украинский приходит вместе с русским,
    // и без просьбы человека их легко перепутать.
    return {
      'en',
      _options.to,
      for (final language in heard.keys)
        if (ears.isReady(language) && (language != 'uk' || interpreter.isReady(language, _options.to))) language,
    }.where(heard.containsKey).toList();
  }

  String targetOf(String language) => switch (_options.mode) {
    TalkMode.pair => language == _options.mine ? _options.other : _options.mine,
    _ => _options.to,
  };

  /// Пары языков для перевода. Какой из «любых» языков прозвучит, заранее неизвестно: он докачается по ходу.
  Set<(String, String)> _pairs(List<String> spoken) {
    final isAny = _options.mode != TalkMode.pair && _options.from == TalkOptions.auto;
    return {
      for (final language in isAny ? [_options.to == 'en' ? 'ru' : 'en'] : spoken)
        if (targetOf(language) != language) (language, targetOf(language)),
    };
  }

  bool _speaks(Iterable<(String, String)> pairs) => _options.isAloud && pairs.any((pair) => canSay(pair.$2));
  bool get wantsPeople => _options.knowsPeople && crowd.isHere && !crowd.isBroken;

  /// Сколько скачать, байты. Для диктовки перевод не нужен.
  int missing({String? only, bool isDictation = false}) {
    final languages = spoken(only: only), pairs = isDictation ? const <(String, String)>{} : _pairs(languages);
    return ears.missingAll(languages) +
        interpreter.missingAll(pairs) +
        (_speaks(pairs) ? voice.missing : 0) +
        (wantsPeople && !isDictation ? crowd.missing : 0);
  }

  /// Какая часть очередного набора скачана.
  double? get part => ears.part ?? interpreter.part ?? voice.part ?? crowd.part;

  /// Докачивает всё нужное; `false` — не вышло. Без различения людей работать можно.
  Future<bool> bring({required bool Function() isWanted, String? only, bool isDictation = false}) async {
    for (final language in spoken(only: only)) {
      if (!isWanted()) return false;
      if (!ears.isReady(language) && !await ears.prepare(language)) return false;
    }
    if (isDictation) return isWanted();
    final pairs = _pairs(spoken(only: only));
    for (final (language, target) in pairs) {
      if (!isWanted()) return false;
      if (!interpreter.isReady(language, target) && !await interpreter.prepare(language, target)) return false;
    }
    if (_speaks(pairs)) {
      if (!await bringVoice()) return false;
      if (pairs.any((pair) => pair.$2 == 'ru') && !stress.isReady) await stress.prepare();
    }
    if (isWanted() && wantsPeople && !crowd.isReady) await crowd.prepare();
    return isWanted();
  }

  Future<bool> bringVoice() async {
    if (!voice.isReady && voice.part == null) await voice.fetch();
    // Его уже могли качать на соседнем экране.
    while (voice.part != null) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    return voice.isReady;
  }
}
