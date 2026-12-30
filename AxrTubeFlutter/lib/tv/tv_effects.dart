import '../effects/scope_style.dart';
import '../settings/settings.dart';
import '../transcript/transcript_style.dart';

/// Что показывать на телевизоре в боевом режиме. Экран один, поэтому виды стенограммы и осциллографа стоят в одном ряду:
/// с телефона появляется тот, чью кнопку нажали последней, а с пульта их перебирают стрелками вверх и вниз.
class TvEffects {
  TvEffects(this._settings);

  final Settings _settings;

  /// Сколько раз вид сменили пультом: по этому числу телефон узнаёт, что выбор сделали здесь.
  int turns = 0;

  static List<Enum> get all => [...TranscriptStyle.offered, ...ScopeStyle.values];

  /// Следующий вид по кругу; [by] — вперёд или назад. Возвращает его название.
  String turn(int by) {
    final now = _settings.scopeOnTv ? _settings.scopeStyle : _settings.transcriptStyle;
    final at = all.indexWhere((one) => one == now), next = all[(at + by) % all.length];
    turns++;
    if (next is ScopeStyle) {
      _settings.pick(scope: next, isScope: true);
      return next.title;
    }
    final words = next as TranscriptStyle;
    _settings.pick(words: words, isScope: false);
    return words.title;
  }

  /// Принимает вид, выбранный на другом устройстве. О чём молчат, то остаётся прежним.
  static void take(Settings settings, Map<Object?, Object?> mode) => settings.pick(
    words: TranscriptStyle.values.asNameMap()[mode['words']],
    scope: ScopeStyle.values.asNameMap()[mode['scope']],
    isScope: switch (mode['isScope']) {
      final bool value => value,
      _ => settings.scopeOnTv,
    },
  );
}
