import 'package:flutter/foundation.dart';

import '../core/saved_map.dart';
import '../effects/scope_style.dart';
import '../player/sponsors.dart';
import '../transcript/transcript_style.dart';

/// Три темы версии для iPhone.
enum Appearance {
  light('Светлая тема'),
  dark('Тёмная тема'),
  matrix('Матрица');

  const Appearance(this.title);
  final String title;
}

/// Когда вместо видео идёт один звук.
enum DataSaver {
  off('Выкл'),
  cellular('На мобильной сети'),
  always('Всегда');

  const DataSaver(this.title);
  final String title;
}

/// Настройки человека. Имена и значения по умолчанию те же, что в версии для iPhone.
/// Новая настройка — это пара «прочитать и записать» здесь и строка на экране настроек.
class Settings extends ChangeNotifier {
  Settings(this._memory);

  final SavedMap _memory;

  /// `null`: человек ещё не выбирал, берём тему телефона.
  Appearance? get appearance => Appearance.values.asNameMap()[_memory['appearance']];
  set appearance(Appearance? value) => _set('appearance', value?.name);

  /// Обложки в «Матрице» зелёные; иначе в своих цветах.
  bool get greenCovers => _flag('greenCovers', orElse: true);
  set greenCovers(bool value) => _set('greenCovers', value);

  bool get combatMode => _flag('combatMode');
  set combatMode(bool value) => _set('combatMode', value);

  /// Мелкие обложки за текстом карточек боевого режима.
  bool get combatCovers => _flag('combatCovers', orElse: true);
  set combatCovers(bool value) => _set('combatCovers', value);

  ScopeStyle get scopeStyle => ScopeStyle.values.asNameMap()[_memory['scopeStyle']] ?? ScopeStyle.fog;
  set scopeStyle(ScopeStyle value) => _set('scopeStyle', value.name);

  TranscriptStyle get transcriptStyle =>
      TranscriptStyle.values.asNameMap()[_memory['transcriptStyle']] ?? TranscriptStyle.sheet;
  set transcriptStyle(TranscriptStyle value) => _set('transcriptStyle', value.name);

  /// На телевизоре в боевом режиме осциллограф, а не стенограмма: чью кнопку нажали последней.
  bool get scopeOnTv => _flag('scopeOnTv');

  /// Меняет заставку одним разом: по частям телевизор показал бы лишнюю.
  void pick({ScopeStyle? scope, TranscriptStyle? words, required bool isScope}) {
    final fresh = {
      'scopeStyle': (scope ?? scopeStyle).name,
      'transcriptStyle': (words ?? transcriptStyle).name,
      'scopeOnTv': isScope,
    };
    final was = {for (final name in fresh.keys) name: _memory[name]};
    fresh.forEach((name, value) => _memory[name] = value);
    if (!mapEquals(was, fresh)) notifyListeners();
  }

  /// Боевой режим прячет Shorts, но выбор человека не меняет.
  bool get showShorts => !_flag('hideShorts') && !combatMode;
  set showShorts(bool value) => _set('hideShorts', !value);

  bool get showMovies => _flag('showMovies');
  set showMovies(bool value) => _set('showMovies', value);

  bool get hideWatched => _flag('hideWatched');
  set hideWatched(bool value) => _set('hideWatched', value);

  bool get autoplay => _flag('autoplay', orElse: true);
  set autoplay(bool value) => _set('autoplay', value);

  bool get keepsHistory => _flag('keepsHistory', orElse: true);
  set keepsHistory(bool value) => _set('keepsHistory', value);

  bool get skipsSponsors => _flag('skipsSponsors', orElse: true);
  set skipsSponsors(bool value) => _set('skipsSponsors', value);

  double get speed => (_memory['speed'] as num?)?.toDouble() ?? 1;
  set speed(double value) => _set('speed', value);

  /// Предел высоты кадра; `null` — «Авто».
  int? get quality => _memory['quality'] as int?;
  set quality(int? value) => _set('quality', value);

  static const qualities = [2160, 1440, 1080, 720, 480, 360, 240, 144];

  /// Язык звуковой дорожки; `null` — выбирает приложение.
  /// На каком языке говорят ролики, пока человек не выбрал другой. Язык системы тут не советчик:
  /// у телевизора он может быть английским. Нет такой дорожки — звучит оригинал.
  static const ownLanguage = 'ru';
  String? get soundLanguage => _memory['soundLanguage'] as String?;
  set soundLanguage(String? value) => _set('soundLanguage', value);

  /// На сотовой сети сохранённые ролики с картинкой ждут Wi-Fi.
  bool get filmsNeedWifi => _flag('filmsNeedWifi');
  set filmsNeedWifi(bool value) => _set('filmsNeedWifi', value);

  /// Торренты качаются и через мобильный интернет: только если человек сам разрешил.
  bool get torrentsOnCellular => _flag('torrentsOnCellular');
  set torrentsOnCellular(bool value) => _set('torrentsOnCellular', value);

  /// Торренты ходят в сеть только через VPN, чтобы их не видел провайдер. Нет VPN — стоят.
  bool get torrentsNeedVpn => _flag('torrentsNeedVpn', orElse: true);
  set torrentsNeedVpn(bool value) => _set('torrentsNeedVpn', value);

  /// Качество картинки для закачки: меньшая сторона кадра.
  int get filmSide => quality ?? 1080;

  DataSaver get dataSaver => DataSaver.values.asNameMap()[_memory['dataSaver']] ?? DataSaver.cellular;
  set dataSaver(DataSaver value) => _set('dataSaver', value.name);

  /// Нужен ли один звук, если человек не выбрал вид для самого ролика.
  bool isSoundOnly({required bool isMetered}) =>
      combatMode ||
      switch (dataSaver) {
        DataSaver.off => false,
        DataSaver.cellular => isMetered,
        DataSaver.always => true,
      };

  /// Первая минута следующего ролика заранее.
  bool get preparesNext => _flag('preparesNext');
  set preparesNext(bool value) => _set('preparesNext', value);

  bool get playsInBackground => _flag('playsInBackground', orElse: true);
  set playsInBackground(bool value) => _set('playsInBackground', value);

  /// В «Сохранённом» вместо столбиков громкости живая волна.
  bool get savedWave => _flag('savedWave');
  set savedWave(bool value) => _set('savedWave', value);

  /// Вспышки под пальцем и на полосе перемотки.
  bool get brightEffects => _flag('brightEffects', orElse: true);
  set brightEffects(bool value) => _set('brightEffects', value);

  /// Предел кэша просмотра, мегабайты.
  int get streamLimit => _memory['streamLimit'] as int? ?? 4096;
  set streamLimit(int value) => _set('streamLimit', value);

  static const streamLimits = [1024, 2048, 4096, 8192, 16384];

  bool get allowsFloating => _flag('allowsFloating', orElse: true);
  set allowsFloating(bool value) => _set('allowsFloating', value);

  bool get deletesWatched => _flag('deletesWatched');
  set deletesWatched(bool value) => _set('deletesWatched', value);

  /// Делить загрузки с другим своим телефоном в домашней сети.
  bool get sharesDownloads => _flag('sharesDownloads', orElse: true);
  set sharesDownloads(bool value) => _set('sharesDownloads', value);

  /// Стенограмма под плеером боевого режима.
  bool get spokenTranscript => _flag('spokenTranscript', orElse: true);
  set spokenTranscript(bool value) => _set('spokenTranscript', value);

  /// Ролики на чужом языке пересказывает русский голос.
  bool get russianVoice => _flag('russianVoice');
  set russianVoice(bool value) => _set('russianVoice', value);

  /// Номер голоса в модели.
  int get voice => _memory['voice'] as int? ?? 5;
  set voice(int value) => _set('voice', value);

  /// У каждого человека свой голос, и в роликах, и в переводчике. Работает, когда скачана нейросеть «Кто говорит».
  bool get manyVoices => _flag('manyVoices', orElse: true);
  set manyVoices(bool value) => _set('manyVoices', value);

  /// «Анна: Привет!» — это роль, и у неё свой голос.
  bool get taleRoles => _flag('taleRoles', orElse: true);
  set taleRoles(bool value) => _set('taleRoles', value);

  /// Музыка в видео из текста: `auto` — по смыслу, `none` — без неё, иначе имя настроения.
  String get taleMusic => _memory['taleMusic'] as String? ?? 'auto';
  set taleMusic(String value) => _set('taleMusic', value);

  // MARK: Вставки

  SponsorAction sponsorAction(SponsorKind kind) =>
      SponsorAction.values.asNameMap()[_memory['sponsor.${kind.name}']] ?? kind.usual;
  void setSponsorAction(SponsorKind kind, SponsorAction value) => _set('sponsor.${kind.name}', value.name);

  /// Более короткие отрезки не трогаем.
  int get shortestSponsor => _memory['shortestSponsor'] as int? ?? 0;
  set shortestSponsor(int seconds) => _set('shortestSponsor', seconds);

  /// Канал и его название: на этих каналах вставки остаются.
  Map<String, String> get sponsorExceptions => switch (_memory['sponsorExceptions']) {
    final Map<String, Object?> map => map.map((id, title) => MapEntry(id, '$title')),
    _ => const {},
  };

  void setSponsorException(String channelId, String? title) => _set('sponsorExceptions', {
    for (final MapEntry(:key, :value) in sponsorExceptions.entries)
      if (key != channelId) key: value,
    channelId: ?title,
  });

  static const speeds = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  /// Счётчик кадров: есть только в пробной версии для Android.
  bool get showsFrames => _flag('frames');
  set showsFrames(bool value) => _set('frames', value);

  bool _flag(String name, {bool orElse = false}) => switch (_memory[name]) {
    final bool value => value,
    _ => orElse,
  };

  void _set(String name, Object? value) {
    if (_memory[name] == value) return;
    _memory[name] = value;
    notifyListeners();
  }
}
