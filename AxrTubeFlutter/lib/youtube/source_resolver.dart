import 'package:http/http.dart' as http;

import '../cinema/cinema_file.dart';
import 'client_profile.dart';
import 'errors.dart';
import 'innertube.dart';
import 'player_info.dart';

/// Адрес, который можно отдать плееру: YouTube уже подтвердил, что отдаёт его.
class PlayableSource {
  const PlayableSource({
    required this.info,
    required this.url,
    required this.agent,
    required this.isHls,
    this.sound,
    this.isKept = false,
    this.mime,
    this.headers,
    this.isBlind = false,
    this.isSame = false,
  });

  final PlayerInfo info;
  final Uri url;

  /// Адрес подписан для конкретного клиента, чужой User-Agent YouTube отклоняет.
  final String agent;
  final bool isHls;

  /// Вид видео с чужого сайта и слова, с которыми сайт его отдаёт.
  final String? mime;
  final Map<String, String>? headers;

  /// Картинка в файле есть, но сейчас не нужна: её не качают и не разбирают.
  final bool isBlind;

  /// Этот поток уже играет: меняется только картинка, звук не прерывается.
  final bool isSame;

  /// Тот же поток, но с картинкой или без неё.
  PlayableSource again({required bool isBlind, bool isSame = true}) => PlayableSource(
    info: info,
    url: url,
    agent: agent,
    isHls: isHls,
    sound: sound,
    isKept: isKept,
    mime: mime,
    headers: headers,
    isBlind: isBlind,
    isSame: isSame,
  );

  /// Звук отдельным файлом: так лежит скачанное видео.
  final Uri? sound;

  /// Адрес прежний: играет то, что осталось в кэше просмотра.
  final bool isKept;

  /// Записанный ролик из сети: его можно хранить на телефоне. Эфир и готовые файлы — нет.
  bool get canKeep => !info.isLive && !url.isScheme('file') && !isCinema(info.videoId);

  /// Фильм, который телевизор читает с телефона.
  static const cinema = 'axrfilm';

  /// Картинки здесь нет: скачан или взят из кэша только звук.
  bool get isSound =>
      sound == null && !isHls && (url.isScheme('file') || (url.queryParameters['mime'] ?? '').startsWith('audio/'));

  /// Способ получить поток: по нему отличаем подведшие источники.
  String get key => '$agent ${isHls ? 'поток' : 'файл'}';

  /// Для журнала.
  String get kind =>
      '${isSound ? 'звук' : 'видео'} ${url.path.startsWith('/tv/')
          ? 'на телевизоре'
          : url.isScheme(cinema)
          ? 'из файла на телефоне'
          : url.isScheme('file')
          ? 'с телефона'
          : isKept
          ? 'из кэша'
          : 'из сети'}';
}

/// Находит рабочий источник ролика до того, как о нём узнает плеер.
/// Новый способ получить поток добавляется строкой в `ladder`.
class SourceResolver {
  SourceResolver(this._tube, this._http);

  static const ladder = [
    ClientProfile.vision,
    ClientProfile.quest,
    ClientProfile.iOS,
    ClientProfile.mobileWeb,
    ClientProfile.android,
  ];
  static const _patience = Duration(seconds: 8);

  final InnerTube _tube;
  final http.Client _http;

  /// `forSaving` — для закачки: у прямого файла YouTube часто не отдаёт середину, поэтому поток идёт первым.
  Future<PlayableSource> resolve(
    String videoId, {
    bool audioOnly = false,
    bool lightest = false,
    bool forSaving = false,
    Set<String> excluded = const {},
  }) async {
    Object? reason;
    for (final client in ladder) {
      try {
        final info = await _tube.player(videoId, client);
        final sources = candidates(info, client, audioOnly: audioOnly, lightest: lightest)
          ..removeWhere((source) => excluded.contains(source.key));
        for (final source in [
          if (forSaving) ...sources.where((one) => one.isHls),
          ...sources.where((one) => !forSaving || !one.isHls),
        ]) {
          if (await _answers(source)) return source;
        }
        reason ??= const Unavailable('YouTube отклонил все адреса ролика');
      } on Exception catch (error) {
        // Лишние запросы с заблокированного адреса продлевают блокировку. Верим только основному клиенту:
        // запасные просят «доказать, что вы не бот» и без неё.
        if (error is Suspected && client == ladder.first) rethrow;
        // Причину называет первый клиент, у запасных она случайна.
        reason ??= error;
      }
    }
    throw reason ?? const Unavailable('YouTube не отдал рабочий поток');
  }

  static List<PlayableSource> candidates(
    PlayerInfo info,
    ClientProfile client, {
    required bool audioOnly,
    bool lightest = false,
  }) {
    PlayableSource source(Uri url, {bool isHls = false}) =>
        PlayableSource(info: info, url: url, agent: client.agent, isHls: isHls);
    final hls = info.hls;
    final audio = info.isLive ? null : info.audio(lightest: lightest)?.url;
    final muxed = info.formats.where((format) => format.isMuxed && format.url != null).toList()
      ..sort((a, b) => b.bitrate - a.bitrate);
    return [
      if (audioOnly && audio != null) source(audio),
      if (hls != null) source(hls, isHls: true),
      if (muxed.firstOrNull?.url case final url?) source(url),
    ];
  }

  /// YouTube часто отдаёт начало файла и отклоняет середину, поэтому просим два байта оттуда.
  static String probeRange(Uri url) {
    final middle = (int.tryParse(url.queryParameters['clen'] ?? '') ?? 0) ~/ 2;
    return 'bytes=$middle-${middle + 1}';
  }

  Future<bool> _answers(PlayableSource source) async {
    final request = http.Request('GET', source.url)..headers['User-Agent'] = source.agent;
    if (!source.isHls) request.headers['Range'] = probeRange(source.url);
    try {
      final answer = await _http.send(request).timeout(_patience);
      await answer.stream.drain<void>().timeout(_patience);
      return answer.statusCode == 200 || answer.statusCode == 206;
    } on Exception {
      return false;
    }
  }
}
