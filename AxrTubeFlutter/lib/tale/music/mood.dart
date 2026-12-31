/// Настроение музыки под чтение.
enum Mood {
  calm('Спокойная'),
  bright('Светлая'),
  sad('Грустная'),
  tense('Тревожная'),
  solemn('Величественная');

  const Mood(this.title);
  final String title;

  /// Приметы настроения: начала слов. «=» — слово почти целиком, «!» — ровно оно: «река» есть, а «рекламы» нет.
  /// При равном счёте побеждает то, что выше.
  static final _signs = {
    tense: _any(
      'страх страш ужас= ужасн опасн угроз тревог тревож паник войн= взрыв убий убил кров= оруж шторм бур= катастроф '
      'авари крик= крич враг= напад погон= темнот кошмар преступ полици суд= арест кризис обруш пожар внезапн ломает '
      'погиб гибел спаса беда! беды! беду! fear afraid terror danger threat panic war! wars! explosi kill= murder '
      'blood= weapon storm= disaster crash scream enem attack nightmare crime= police arrest crisis collapse',
    ),
    sad: _any(
      'груст печал тоск слез= слёз= плак плач= одиноч одинок потер= потеря утрат прощай прощан расста умер= умира смерт '
      'похорон горя! горе! горьк жаль! болезн больн забыт никогда! sad! sadly tears cry! crying lonely alone! grief '
      'mourn death died funeral sorrow goodbye regret',
    ),
    solemn: _any(
      'истори велик величи импер цар= король короле герой герои подвиг наци народ государ президент космос космич '
      'вселенн галакт планет звезд= звёзд древн тысячелет цивилизац судьб вечн открыти= учены учёны history empire '
      'king! hero= nation president universe galax planet stars! ancient centur civiliz destiny eternal discover scien',
    ),
    bright: _any(
      'радост рад! рада! рады! счаст весел= весёл смех= смея улыб праздн любов= любим= друз= солн свет! светл ярк удач '
      'успех успеш побед= мечт красив чудес замечат прекрас отличн поздрав подар= детств happy happi joy= smil laugh '
      'love= friend sun! sunny bright success dream= beautiful wonderful celebrat gift= fun!',
    ),
    calm: _any(
      'спокой тиш= тих= мирно уют отдых отдохн мягк неспеш нежн медленн природ лес= рек= дожд сон! сны! засып дыш= '
      'чай! чая! сады! саду! calm= quiet peace gentl soft= slowly relax sleep= breath nature! forest river= garden',
    ),
  };

  static RegExp _any(String signs) {
    final stems = [
      for (final sign in signs.split(' '))
        if (sign.endsWith('!'))
          sign.replaceAll('!', r'(?!\p{L})')
        else if (sign.endsWith('='))
          sign.replaceAll('=', r'\p{L}{0,2}(?!\p{L})')
        else
          sign,
    ];
    return RegExp('(?<!\\p{L})(?:${stems.join('|')})', caseSensitive: false, unicode: true);
  }

  /// На что похож текст. Не похож ни на что — `null`.
  static Mood? of(String text) {
    Mood? best;
    var most = 0;
    for (final MapEntry(key: mood, value: signs) in _signs.entries) {
      final count = signs.allMatches(text).length;
      if (count > most) (best, most) = (mood, count);
    }
    return best;
  }
}

/// С какого места звучит настроение, миллисекунды.
typedef MoodTurn = ({int at, Mood mood});

abstract final class MoodPlan {
  /// Кусок с одной музыкой — абзац, но не короче [_least]: иначе она мечется вслед за каждым словом.
  static const _least = 7000, _most = 25000;

  /// [lines] — фразы, когда каждая началась и последняя ли в абзаце. Кусок без примет продолжает прежнее настроение.
  static List<MoodTurn> of(List<({int at, String text, bool endsParagraph})> lines) {
    final whole = Mood.of(lines.map((line) => line.text).join(' ')) ?? Mood.calm;
    final result = <MoodTurn>[];
    for (var first = 0; first < lines.length;) {
      var next = first + 1;
      while (next < lines.length) {
        final length = lines[next].at - lines[first].at;
        if (length >= _most || lines[next - 1].endsParagraph && length >= _least) break;
        next++;
      }
      final mood = Mood.of(lines.getRange(first, next).map((line) => line.text).join(' '));
      final now = mood ?? result.lastOrNull?.mood ?? whole;
      if (result.lastOrNull?.mood != now) result.add((at: first == 0 ? 0 : lines[first].at, mood: now));
      first = next;
    }
    return result;
  }
}
