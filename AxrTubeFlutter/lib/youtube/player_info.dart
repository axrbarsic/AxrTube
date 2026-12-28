import 'dart:io';

import '../core/json.dart';
import 'errors.dart';

/// Одна дорожка или файл ролика.
class MediaFormat {
  const MediaFormat({
    required this.itag,
    required this.mimeType,
    required this.url,
    required this.bitrate,
    required this.height,
    this.width = 0,
    this.isDubbed = false,
    this.isRussian = false,
  });

  final int itag;
  final String mimeType;
  final Uri? url;
  final int bitrate;
  final int width, height;

  /// Меньшая сторона кадра: по ней называют качество.
  int get side => width > 0 && width < height ? width : height;

  /// Перевод: исходная дорожка помечена как основная, остальные нет.
  final bool isDubbed;

  /// Русская дорожка среди нескольких, пусть и перевод.
  final bool isRussian;

  bool get isAudio => mimeType.startsWith('audio/');

  /// Файл со звуком и картинкой: в типе названы сразу два кодека.
  bool get isFilm => mimeType.startsWith('video/') && !isMuxed;
  bool get isMuxed => mimeType.startsWith('video/') && mimeType.contains(', ');
}

/// Дорожка субтитров: файл WebVTT на одном языке.
class CaptionTrack {
  const CaptionTrack({required this.url, required this.language, required this.name, required this.isRecognized});

  final Uri url;
  final String language, name;

  /// Распознана автоматически, а не написана автором.
  final bool isRecognized;

  bool get isRussian => language.startsWith('ru');

  /// Та же дорожка, переведённая самим YouTube.
  Uri get inRussian => url.replace(queryParameters: {...url.queryParameters, 'tlang': 'ru'});

  static List<CaptionTrack> readAll(Json answer) => [
    for (final track in answer.at(['captions', 'playerCaptionsTracklistRenderer', 'captionTracks']).list)
      if (track['baseUrl'].link case final url?)
        CaptionTrack(
          url: url.replace(queryParameters: {...url.queryParameters, 'fmt': 'vtt'}),
          language: track['languageCode'].string ?? '',
          name: track['name'].text ?? track['languageCode'].string ?? '',
          isRecognized: track['kind'].string == 'asr' || (track['vssId'].string ?? '').startsWith('a.'),
        ),
  ];
}

/// Всё, что нужно плееру: описание ролика и адреса потоков.
class PlayerInfo {
  const PlayerInfo({
    this.captions = const [],
    this.reports = const (start: null, watched: null),
    required this.videoId,
    required this.title,
    required this.channel,
    required this.duration,
    required this.isLive,
    required this.hls,
    required this.formats,
  });

  final String videoId, title, channel;
  final Duration duration;
  final bool isLive;
  final Uri? hls;
  final List<MediaFormat> formats;
  final List<CaptionTrack> captions;

  /// Куда сообщать о просмотре.
  final ({Uri? start, Uri? watched}) reports;

  static ({Uri? start, Uri? watched}) readReports(Json answer) {
    final places = answer['playbackTracking'];
    return (
      start: places.at(['videostatsPlaybackUrl', 'baseUrl']).link,
      watched: places.at(['videostatsWatchtimeUrl', 'baseUrl']).link,
    );
  }

  /// Лучший русский звук, а если его нет, то оригинал. На медленной сети берут самый лёгкий.
  MediaFormat? audio({bool lightest = false}) {
    final playable = formats.where((format) => format.isAudio && format.url != null);
    final russian = playable.where((format) => format.isRussian),
        original = playable.where((format) => !format.isDubbed);
    final pool = [russian, original, playable].firstWhere((some) => some.isNotEmpty, orElse: () => playable).toList()
      ..sort((a, b) => a.bitrate - b.bitrate);
    if (pool.isEmpty) return null;
    return lightest ? pool.first : pool.last;
  }

  /// Отдельная картинка без звука не крупнее [side] по меньшей стороне. AVC и VP9 играет любой телефон, AV1 — нет.
  MediaFormat? picture({required int side}) {
    final films = [
      for (final format in formats)
        if (format.isFilm && format.url != null && !format.mimeType.contains('av01')) format,
    ];
    if (films.isEmpty) return null;
    films.sort((a, b) => a.side - b.side);
    final best = (films.where((film) => film.side <= side).lastOrNull ?? films.first).side;
    final same = [...films.where((film) => film.side == best)];
    return same.where((film) => film.mimeType.contains('avc1')).firstOrNull ?? same.first;
  }

  /// Русские субтитры, затем английские, затем любые; авторские важнее распознанных.
  CaptionTrack? get bestCaptions {
    int rank(CaptionTrack track) =>
        (track.isRussian ? 0 : (track.language.startsWith('en') ? 2 : 4)) + (track.isRecognized ? 1 : 0);
    return captions.fold(null, (best, track) => best == null || rank(track) < rank(best) ? track : best);
  }

  /// Плеер Apple не играет WebM: такие дорожки ему не показываем вовсе.
  static bool skipsWebm = Platform.isIOS;

  static PlayerInfo read(Json answer, String videoId) {
    final streams = answer['streamingData'], status = answer['playabilityStatus'];
    if (!streams.exists && status['status'].string != 'OK') {
      final reason =
          status['reason'].string ??
          status.at(['errorScreen', 'playerErrorMessageRenderer', 'subreason']).text ??
          'Ролик недоступен';
      if (Suspected.isMeant(reason)) throw const Suspected();
      throw status['status'].string == 'LOGIN_REQUIRED' ? SignInRequired(reason) : Unavailable(reason);
    }
    final about = answer['videoDetails'];
    // Ответ про другой ролик (например, заставку) играть нельзя.
    if (about['videoId'].string case final other? when other != videoId) {
      throw const Unavailable('Ответ о другом ролике');
    }
    final formats = [
      for (final entry in [...streams['formats'].list, ...streams['adaptiveFormats'].list])
        if (entry['itag'].integer case final itag?)
          if (!skipsWebm || !(entry['mimeType'].string ?? '').contains('webm'))
            MediaFormat(
              itag: itag,
              mimeType: entry['mimeType'].string ?? '',
              url: entry['url'].link,
              bitrate: entry['bitrate'].integer ?? 0,
              height: entry['height'].integer ?? 0,
              width: entry['width'].integer ?? 0,
              isRussian: (entry['audioTrack']['id'].string ?? '').startsWith('ru'),
              isDubbed: entry['audioTrack'].exists && !entry['audioTrack']['audioIsDefault'].isTrue,
            ),
    ];
    final hls = streams['hlsManifestUrl'].link;
    if (hls == null && !formats.any((format) => format.url != null)) {
      throw const Unavailable('YouTube не прислал открытых адресов');
    }
    return PlayerInfo(
      videoId: videoId,
      title: about['title'].string ?? '',
      channel: about['author'].string ?? '',
      duration: Duration(seconds: about['lengthSeconds'].integer ?? 0),
      isLive: about['isLive'].isTrue,
      hls: hls,
      formats: formats,
      captions: CaptionTrack.readAll(answer),
      reports: readReports(answer),
    );
  }
}
