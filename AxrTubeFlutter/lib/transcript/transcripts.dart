import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../cinema/cinema_file.dart';
import '../core/saved_map.dart';
import '../downloads/saved_sound.dart';
import '../journal/journal.dart';
import '../sense/facts.dart';
import '../youtube/client_profile.dart';
import '../youtube/errors.dart';
import '../youtube/innertube.dart';
import '../youtube/player_info.dart';
import '../youtube/source_resolver.dart';
import 'caption_source.dart';
import 'web_vtt.dart';

/// Переводит реплики на самом телефоне; `null` — не умеет или отказался.
typedef TranslateCues = Future<List<String>?> Function(String videoId, List<String> texts);

/// Стенограмма ролика: с телефона, если звук скачан, иначе с YouTube. Чужой язык переводится на русский.
class Transcripts {
  Transcripts(
    this._tube, {
    required this._saved,
    this._folder,
    this._translate,
    DateTime Function() now = DateTime.now,
    SavedMap? memory,
  }) : _source = CaptionSource(_tube, now: now, memory: memory);

  static const _remembered = 10, _keptTranslations = 100;

  /// Дорожки у всех клиентов одни и те же: дальше спрашивать незачем.
  static const _clients = 3;
  static const _log = AppLog('Captions');

  final InnerTube _tube;
  final CaptionSource _source;
  final SavedSound? Function(String videoId) _saved;

  /// Перевод на телефоне. Без него переводит YouTube, а он отказывает чаще.
  final TranslateCues? _translate;

  /// Готовые русские тексты: каждый лишний запрос приближает отказ YouTube.
  final Directory? _folder;
  final _recent = <String, List<Cue>>{};

  /// Тексты, которые телефон переводит прямо сейчас.
  final _translating = <String, Future<void>>{};

  /// Ждёт, пока телефон закончит перевод этого ролика, если он идёт.
  Future<void> settled(String videoId) => _translating[videoId] ?? Future.value();

  /// Языки полученных дорожек.
  final _languages = <String, String>{};
  String? languageOf(String videoId) => _languages[videoId];

  /// На каком языке в ролике говорят: эту речь распознал сам YouTube.
  final _spoken = <String, String>{};
  String? spokenIn(String videoId) => _spoken[videoId];

  /// Распознавание на телефоне узнало язык ролика без субтитров.
  void hearLanguage(String videoId, String language) => _spoken[videoId] = language;

  /// Речь ролика без субтитров, которую телефон расслышал сам. Второй раз слушать не придётся.
  void keepHeard(String videoId, String language, List<Cue> cues) {
    if (cues.isEmpty || _languages[videoId] == 'ru') return;
    _languages[videoId] = language;
    _remember(videoId, cues);
    _write('$videoId.$language', WebVtt.text(cues));
    _renewed.add(videoId);
  }

  /// Русский текст, готовый целиком: дальше он берётся с телефона.
  void keepRussian(String videoId, List<Cue> cues) {
    _remember(videoId, cues);
    _keep(videoId, WebVtt.text(cues));
    _renewed.add(videoId);
  }

  /// Текст, который отдаёт другое устройство; `null` — не отдало, спрашиваем сами.
  Future<List<Cue>?> Function(String videoId)? given;

  /// Ролики, чей текст за это время стал русским.
  final _renewed = StreamController<String>.broadcast();
  Stream<String> get renewed => _renewed.stream;

  /// Другое устройство прислало текст этого ролика.
  void renew(String videoId) => _renewed.add(videoId);

  /// Человек нажал «Повторить»: одна попытка разрешена раньше срока.
  void allowOnce() => _source.allowOnce();

  Future<List<Cue>> of(String videoId) async {
    if (isCinema(videoId)) return const [];
    if (_recent[videoId] case final known?) return known;
    if (await given?.call(videoId) case final ready?) return ready;
    final offline = _saved(videoId)?.readCues() ?? const [];
    final List<Cue> cues =
        _translated(videoId) ??
        _heard(videoId) ??
        (offline.isNotEmpty ? offline : await Facts.timed('стенограмма', () => _load(videoId)));
    _remember(videoId, cues);
    if (!_isRussian(cues) && _translate != null) {
      _translating[videoId] ??= _translateHere(videoId, cues).whenComplete(() {
        // Вернуть отсюда удалённое нельзя: ожидание стало бы ждать само себя.
        unawaited(_translating.remove(videoId));
      });
    }
    return cues;
  }

  void _remember(String videoId, List<Cue> cues) {
    if (_recent.length >= _remembered && !_recent.containsKey(videoId)) _recent.remove(_recent.keys.first);
    _recent[videoId] = cues;
  }

  /// Одна выбранная дорожка.
  Future<List<Cue>> track(CaptionTrack track) async => WebVtt.read(await _source.text(track.url));

  /// Дорожка для скачанного звука, по возможности сразу русская.
  Future<String> textOf(CaptionTrack track) async {
    if (!track.isRussian && _translate == null) {
      final text = await _source.russian(track);
      if (WebVtt.read(text).isNotEmpty) return text;
    }
    return _source.text(track.url);
  }

  Future<List<Cue>> _load(String videoId) async {
    Object? reason;
    for (final ClientProfile client in SourceResolver.ladder.take(_clients)) {
      try {
        final info = await _tube.player(videoId, client), track = info.bestCaptions;
        for (final one in info.captions) {
          if (one.isRecognized) _spoken[videoId] = one.language;
        }
        if (track == null) continue;
        final text = await textOf(track), cues = WebVtt.read(text);
        if (cues.isEmpty) continue;
        _languages[videoId] = track.language;
        // Перевод на месте русским ещё не стал; перевод YouTube и русскую дорожку храним.
        if (track.isRussian || _isRussian(cues)) _keep(videoId, text);
        return cues;
      } on TooMany catch (error) {
        reason = error;
        break;
      } on Exception catch (error) {
        reason ??= error;
      }
    }
    throw reason ?? const Unavailable('У ролика нет субтитров');
  }

  /// Русский ли текст: больше половины букв — кириллица.
  static bool _isRussian(List<Cue> cues) {
    final text = cues.take(100).map((cue) => cue.text).join();
    final russian = RegExp('[а-яё]', caseSensitive: false).allMatches(text).length;
    return russian * 2 > russian + RegExp('[a-z]', caseSensitive: false).allMatches(text).length;
  }

  /// Пока телефон переводит, на экране остаётся язык ролика.
  Future<void> _translateHere(String videoId, List<Cue> cues) async {
    final translate = _translate;
    if (translate == null) return;
    try {
      final texts = await translate(videoId, [for (final cue in cues) cue.text]);
      if (texts == null || texts.length != cues.length) return;
      // Русский голос успел раньше: его слова и остаются, иначе текст разошёлся бы с голосом.
      if (_languages[videoId] == 'ru') return;
      final russian = [
        for (final (index, cue) in cues.indexed)
          Cue(start: cue.start, end: cue.end, text: texts[index], shownAt: cue.shownAt),
      ];
      keepRussian(videoId, russian);
    } on Exception catch (error) {
      _log.notice('$videoId: телефон не перевёл: $error');
    }
  }

  // MARK: Русские тексты на диске

  File? _file(String videoId) => _folder == null ? null : File('${_folder.path}/$videoId.vtt');

  List<Cue>? _translated(String videoId) {
    final file = _file(videoId);
    if (file == null || !file.existsSync()) return null;
    final cues = WebVtt.read(utf8.decode(file.readAsBytesSync(), allowMalformed: true));
    if (cues.isEmpty) return null;
    _languages[videoId] = 'ru';
    return cues;
  }

  /// Язык услышанного стоит в имени файла.
  List<Cue>? _heard(String videoId) {
    final folder = _folder;
    if (folder == null || !folder.existsSync()) return null;
    for (final file in folder.listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last.split('.');
      if (name.length != 3 || name.first != videoId) continue;
      _languages[videoId] = _spoken[videoId] = name[1];
      return WebVtt.read(utf8.decode(file.readAsBytesSync(), allowMalformed: true));
    }
    return null;
  }

  void _keep(String videoId, String text) {
    _languages[videoId] = 'ru';
    _write(videoId, text);
  }

  void _write(String name, String text) {
    final folder = _folder;
    if (folder == null) return;
    try {
      folder.createSync(recursive: true);
      File('${folder.path}/$name.vtt').writeAsStringSync(text);
      final files = folder.listSync().whereType<File>().toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      for (final old in files.skip(_keptTranslations)) {
        old.deleteSync();
      }
    } on FileSystemException catch (error) {
      _log.notice('Текст не сохранён: $error');
    }
  }
}
