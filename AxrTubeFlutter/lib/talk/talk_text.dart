import '../journal/journal.dart';
import '../tale/language_guess.dart';
import '../tale/tale_language.dart';
import '../tale/tale_text.dart';
import 'remark.dart';
import 'talk_options.dart';
import 'talk_packs.dart';
import 'talk_shelf.dart';

/// Перевод набранного текста; строки остаются на своих местах.
class TalkText {
  TalkText(this._packs, this._options, this._shelf, {required this._guess, required this._onNotice});

  static const _portion = 6;

  final TalkPacks _packs;
  final TalkOptions _options;
  final TalkShelf _shelf;

  /// Язык текста по мнению системы.
  final Future<String?> Function(String text) _guess;
  final void Function(String text) _onNotice;

  /// Перевод и его язык; `null` — не вышло, и об этом уже сказано.
  Future<(String text, String language)?> translate(String text) async {
    final interpreter = _packs.interpreter, isAny = _options.from == TalkOptions.auto;
    final from = isAny ? interpreter.known(await _guess(text) ?? guessLanguage(text)) : _options.from;
    if (from == null) return _refuse('Не понял, на каком языке текст. Выберите язык сами');
    // Написано уже на том языке, на который переводим, — значит, нужен обратный перевод.
    final others = [if (!isAny || from != _options.to) _options.to, _options.other, _options.mine, 'en'];
    final to = isAny ? others.firstWhere((one) => one != from, orElse: () => 'ru') : _options.to;
    if (from == to) return (text, to);
    try {
      if (!interpreter.isReady(from, to) && !await interpreter.prepare(from, to)) {
        return _refuse('Язык не скачался. Проверьте интернет');
      }
      final done = await _put(text, from, to);
      if (done == null) return _refuse('Перевод не вышел. Попробуйте ещё раз');
      final tale = _shelf.begin(TalkMode.text);
      tale.remarks.add(Remark(0, from, to, [RemarkPart(null, 0, 0, text)..translated = done]));
      _shelf.save();
      return (done, to);
    } on Exception catch (error) {
      const AppLog('Talk').error('[talk] перевод текста $from→$to: $error');
      return _refuse('Перевод не вышел. Попробуйте ещё раз');
    }
  }

  Null _refuse(String why) {
    _onNotice(why);
    return null;
  }

  Future<String?> _put(String text, String from, String to) async {
    final lines = [for (final line in text.split('\n')) TaleText.sentences(line)];
    final flat = [for (final line in lines) ...line], done = <String>[];
    while (done.length < flat.length) {
      final some = await _packs.interpreter.translate(from, flat.skip(done.length).take(_portion).toList(), target: to);
      if (some == null || some.isEmpty) return null;
      done.addAll(some);
    }
    final rest = done.iterator, glue = wordless.contains(to) ? '' : ' ';
    return [
      for (final line in lines) [for (final _ in line) (rest..moveNext()).current.trim()].join(glue),
    ].join('\n');
  }
}
