import '../dub/voices.dart';

/// Роли в тексте: строки вида «Анна: Привет!». У каждой роли свой голос, а имя вслух не читается.
abstract final class TaleRoles {
  /// Имя — одно-три слова с заглавной буквы, после двоеточия есть что сказать.
  static final _line = RegExp(
    r'^([\p{Lu}][\p{L}\p{N}.-]{0,24}(?: [\p{L}\p{N}.-]{1,24}){0,2}):\s+(?=\S)',
    unicode: true,
  );

  /// Больше ролей не бывает: это уже список, а не разговор.
  static const _most = 10;

  /// Начинают строку с двоеточием, но не говорят.
  static const _words = {
    'внимание', 'важно', 'вывод', 'например', 'примечание', 'источник', 'итог', 'совет', 'вопрос', 'ответ', //
    'note', 'example', 'important', 'source', 'tip', 'warning', 'summary', 'question', 'answer',
  };

  /// Мужские имена, похожие на женские.
  static const _men = {
    'никита', 'илья', 'фома', 'лука', 'кузьма', 'саша', 'миша', 'паша', 'гриша', 'лёша', 'леша', 'дима', 'вова', //
    'серёжа', 'сережа', 'ваня', 'петя', 'коля', 'толя', 'витя', 'костя', 'вася', 'федя', 'папа', 'дедушка', 'дядя',
    'мужчина', 'судья', 'joshua', 'luca', 'noah',
  };
  static const _women = {
    'любовь', 'мать', 'дочь', 'элис', 'mary', 'alice', 'kate', 'jane', 'anne', 'emily', 'lucy', 'mom', 'mother', //
    'woman', 'rachel', 'susan', 'helen', 'claire', 'sophie', 'grace', 'rose', 'nicole', 'betty', 'nancy',
  };

  /// Имя в начале строки; `null` — его нет.
  static String? nameIn(String line) => _line.firstMatch(line)?[1];
  static String withoutName(String line) => line.replaceFirst(_line, '');

  /// Роли по порядку. Одно имя на весь текст — ещё не разговор.
  static List<String> find(Iterable<String> lines) {
    final count = <String, int>{};
    for (final line in lines) {
      final name = nameIn(line);
      if (name != null && !_words.contains(name.toLowerCase())) count[name] = (count[name] ?? 0) + 1;
    }
    final isTalk = count.length > 1 || count.values.any((times) => times > 1);
    return isTalk && count.length <= _most ? [...count.keys] : const [];
  }

  static bool isWoman(String name) {
    final first = name.split(' ').first.toLowerCase();
    if (_men.contains(first)) return false;
    return _women.contains(first) || RegExp(r'[аяa]$').hasMatch(first);
  }

  /// Голоса ролей: выбранные человеком, а остальным — подходящие и разные. Рассказчик говорит голосом [narrator].
  static Map<String, int> voices(List<String> names, Map<String, int> chosen, int narrator) {
    final taken = {narrator, for (final name in names) ?chosen[name]}, result = <String, int>{};
    for (final name in names) {
      final voice = chosen[name] ?? Voices.near(isWoman(name) ? 210 : 130, taken: taken, favourite: narrator);
      taken.add(voice);
      result[name] = voice;
    }
    return result;
  }
}
