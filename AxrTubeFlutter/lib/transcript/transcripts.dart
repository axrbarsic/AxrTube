import '../downloads/saved_sound.dart';
import '../youtube/client_profile.dart';
import '../youtube/errors.dart';
import '../youtube/innertube.dart';
import '../youtube/player_info.dart';
import '../youtube/source_resolver.dart';
import 'web_vtt.dart';

/// Стенограмма ролика: с телефона, если звук скачан, иначе с YouTube.
class Transcripts {
  Transcripts(this._tube, {required this._saved});

  static const _remembered = 10;

  final InnerTube _tube;
  final SavedSound? Function(String videoId) _saved;
  final _recent = <String, List<Cue>>{};

  /// Язык дорожек, полученных с YouTube.
  final _languages = <String, String>{};
  String? languageOf(String videoId) => _languages[videoId];

  Future<List<Cue>> of(String videoId) async {
    if (_recent[videoId] case final known?) return known;
    final offline = _saved(videoId)?.readCues() ?? const [];
    final cues = offline.isNotEmpty ? offline : await _load(videoId);
    if (_recent.length >= _remembered) _recent.remove(_recent.keys.first);
    return _recent[videoId] = cues;
  }

  /// Одна выбранная дорожка.
  Future<List<Cue>> track(CaptionTrack track) async => WebVtt.read(await _tube.page(track.url) ?? '');

  Future<List<Cue>> _load(String videoId) async {
    Object? reason;
    for (final ClientProfile client in SourceResolver.ladder) {
      try {
        final track = (await _tube.player(videoId, client)).bestCaptions;
        if (track == null) continue;
        final cues = await this.track(track);
        if (cues.isEmpty) continue;
        _languages[videoId] = track.language;
        return cues;
      } on Exception catch (error) {
        reason ??= error;
      }
    }
    throw reason ?? const Unavailable('У ролика нет субтитров');
  }
}
