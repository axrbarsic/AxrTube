import 'dart:convert';
import 'dart:io';

import '../downloads/saved_sound.dart';
import '../journal/journal.dart';
import '../youtube/client_profile.dart';
import '../youtube/errors.dart';
import '../youtube/innertube.dart';
import '../youtube/player_info.dart';
import '../youtube/source_resolver.dart';
import 'web_vtt.dart';

/// Стенограмма ролика: с телефона, если звук скачан, иначе с YouTube. Чужой язык переводится на русский.
class Transcripts {
  Transcripts(this._tube, {required this._saved, this._folder, this._now = DateTime.now});

  static const _remembered = 10, _keptTranslations = 100;
  static const _log = AppLog('Captions');

  final InnerTube _tube;
  final SavedSound? Function(String videoId) _saved;

  final DateTime Function() _now;

  /// До каких пор не просить тексты и переводы и сколько ждать в следующий раз.
  DateTime? _closed, _closedTranslation;
  var _pause = _firstPause;
  static const _firstPause = Duration(minutes: 15), _longestPause = Duration(hours: 2);

  /// Готовые русские тексты: каждый лишний запрос приближает отказ YouTube.
  final Directory? _folder;
  final _recent = <String, List<Cue>>{};

  /// Язык дорожек, полученных с YouTube.
  final _languages = <String, String>{};
  String? languageOf(String videoId) => _languages[videoId];

  Future<List<Cue>> of(String videoId) async {
    if (_recent[videoId] case final known?) return known;
    final offline = _saved(videoId)?.readCues() ?? const [];
    final cues = offline.isNotEmpty ? offline : _translated(videoId) ?? await _load(videoId);
    if (_recent.length >= _remembered) _recent.remove(_recent.keys.first);
    return _recent[videoId] = cues;
  }

  /// Одна выбранная дорожка.
  Future<List<Cue>> track(CaptionTrack track) async => WebVtt.read(await _text(track.url));

  Future<String> _text(Uri link) async {
    if (_closed case final until? when _now().isBefore(until)) throw TooMany(until);
    try {
      final text = await _tube.page(link, minds: true) ?? '';
      _pause = _firstPause;
      return text;
    } on HttpFailure {
      // Отказ действует на всю сеть: другой ролик и другой клиент получат то же самое.
      final until = _closed = _now().add(_pause);
      _log.error('YouTube не отдаёт тексты, пауза ${_pause.inMinutes} мин');
      _pause = _pause * 2 > _longestPause ? _longestPause : _pause * 2;
      throw TooMany(until);
    }
  }

  /// Перевод YouTube ограничивает строже самого текста, поэтому его отказ считается отдельно.
  Future<String> _russian(CaptionTrack track) async {
    if (_closedTranslation case final until? when _now().isBefore(until)) return '';
    try {
      return await _tube.page(track.inRussian, minds: true) ?? '';
    } on HttpFailure {
      _closedTranslation = _now().add(_firstPause);
      return '';
    }
  }

  Future<List<Cue>> _load(String videoId) async {
    if (_closed case final until? when _now().isBefore(until)) throw TooMany(until);
    Object? reason;
    (String, List<Cue>)? original;
    for (final ClientProfile client in SourceResolver.ladder) {
      try {
        final track = (await _tube.player(videoId, client)).bestCaptions;
        if (track == null) continue;
        if (!track.isRussian) {
          // Перевод YouTube часто отклоняет, а адрес другого клиента может сработать.
          final text = await _russian(track), cues = WebVtt.read(text);
          if (cues.isNotEmpty) {
            _keep(videoId, text);
            return cues;
          }
          _log.notice('$videoId: перевод ${track.language} через ${client.name} не дали');
          if (original != null) continue;
        }
        final text = await _text(track.url), cues = WebVtt.read(text);
        if (cues.isEmpty) continue;
        if (track.isRussian) _keep(videoId, text);
        original = (track.language, cues);
        if (track.isRussian) break;
      } on TooMany catch (error) {
        reason = error;
        break;
      } on Exception catch (error) {
        reason ??= error;
      }
    }
    // Лучше текст на языке ролика, чем никакого.
    if (original case (final language, final cues)?) {
      _languages[videoId] = language;
      return cues;
    }
    throw reason ?? const Unavailable('У ролика нет субтитров');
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

  void _keep(String videoId, String text) {
    _languages[videoId] = 'ru';
    final folder = _folder;
    if (folder == null) return;
    try {
      folder.createSync(recursive: true);
      _file(videoId)!.writeAsStringSync(text);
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
