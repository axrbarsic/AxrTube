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
  Transcripts(this._tube, {required this._saved, this._folder});

  static const _remembered = 10, _keptTranslations = 100;
  static const _log = AppLog('Captions');

  final InnerTube _tube;
  final SavedSound? Function(String videoId) _saved;

  /// Готовые переводы: YouTube делает их неохотно, второй раз просить не стоит.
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
  Future<List<Cue>> track(CaptionTrack track) async => WebVtt.read(await _tube.page(track.url) ?? '');

  Future<List<Cue>> _load(String videoId) async {
    Object? reason;
    (String, List<Cue>)? original;
    for (final ClientProfile client in SourceResolver.ladder) {
      try {
        final track = (await _tube.player(videoId, client)).bestCaptions;
        if (track == null) continue;
        if (!track.isRussian) {
          // Перевод YouTube часто отклоняет, а адрес другого клиента может сработать.
          final text = await _tube.page(track.inRussian) ?? '', cues = WebVtt.read(text);
          if (cues.isNotEmpty) {
            _keep(videoId, text);
            return cues;
          }
          _log.notice('$videoId: перевод ${track.language} через ${client.name} не дали');
          if (original != null) continue;
        }
        final cues = await this.track(track);
        if (cues.isEmpty) continue;
        original = (track.language, cues);
        if (track.isRussian) break;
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

  // MARK: Переводы на диске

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
      _log.notice('Перевод не сохранён: $error');
    }
  }
}
