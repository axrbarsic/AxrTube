import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/json.dart';
import '../journal/journal.dart';
import '../youtube/video_link.dart';
import 'cinema_file.dart';

/// Чем сайт отдаёт видео.
enum WebKind {
  hls('application/x-mpegURL'),
  dash('application/dash+xml'),
  file(null);

  const WebKind(this.mime);

  final String? mime;
}

bool isWebFilm(String? id) => id != null && id.startsWith(WebFilm.mark);

/// Видео со страницы сайта: настоящий адрес и слова, без которых сайт его не отдаст.
/// Адрес живёт недолго, а в словах бывает вход на сайт, поэтому на диск это не пишется.
class WebFilm {
  WebFilm({required this.url, required this.kind, this.headers = const {}, this.isLive = false});

  /// Телефон прислал; `null` — это не видео с сайта.
  static WebFilm? read(Map<String, Object?>? map) {
    if (map case {'web': final String address, 'kind': final String kind}) {
      final url = Uri.tryParse(address), known = WebKind.values.asNameMap()[kind];
      if (known == null || !isAddress(url)) return null;
      return WebFilm(
        url: url!,
        kind: known,
        isLive: map['live'] == true,
        headers: {
          if (map['headers'] case final Map<Object?, Object?> said)
            for (final MapEntry(:key, :value) in said.entries)
              if (key is String && names.contains(key) && value is String && !value.contains(RegExp(r'[\r\n]')))
                key: value,
        },
      );
    }
    return null;
  }

  static const mark = '${CinemaFile.mark}web-', names = {'User-Agent', 'Referer', 'Origin', 'Cookie'};
  static const _log = AppLog('Cinema'), _patience = Duration(seconds: 8);

  static bool isAddress(Uri? url) =>
      url != null && (url.isScheme('https') || url.isScheme('http')) && url.host.isNotEmpty;

  final Uri url;
  WebKind kind;
  final Map<String, String> headers;
  final bool isLive;

  Map<String, Object?> toMap() => {'web': '$url', 'kind': kind.name, 'headers': headers, if (isLive) 'live': true};

  /// По адресу не всегда видно, что это за видео: тогда смотрим, как оно начинается.
  Future<void> look(http.Client client) async {
    if (kind != WebKind.file || RegExp(r'\.(mp4|m4v|webm|mkv|mov)$', caseSensitive: false).hasMatch(url.path)) return;
    try {
      final request = http.Request('GET', url)..headers.addAll({...headers, 'Range': 'bytes=0-1023'});
      final answer = await client.send(request).timeout(_patience);
      final start = await answer.stream.first.timeout(_patience);
      kind = kindOf(answer.headers['content-type'] ?? '', utf8.decode(start.take(512).toList(), allowMalformed: true));
    } on Object catch (error) {
      // Не вышло узнать — пусть разбирается плеер.
      _log.notice('[web] вид видео не узнан: ${error.runtimeType}');
    }
  }

  static WebKind kindOf(String type, String start) {
    final kind = type.toLowerCase();
    if (kind.contains('mpegurl') || start.trimLeft().startsWith('#EXTM3U')) return WebKind.hls;
    if (kind.contains('dash+xml') || start.contains('<MPD')) return WebKind.dash;
    return WebKind.file;
  }
}

/// Что рассказала страница: само видео, как оно называется и где в нём остановились.
class WebFind {
  const WebFind({required this.film, required this.page, required this.title, required this.at, this.isLocked = false});

  /// `null` — видео на странице нет.
  static WebFind? read(Json said) {
    final page = Uri.tryParse(said['page'].string ?? ''), url = Uri.tryParse(said['url'].string ?? '');
    if (!WebFilm.isAddress(page)) return null;
    return WebFind(
      film: WebFilm.isAddress(url) ? _film(said, url!, page!) : null,
      page: page!,
      title: (said['title'].string ?? '').trim(),
      at: Duration(milliseconds: ((said['at'].number ?? 0) * 1000).clamp(0, 1 << 40).round()),
      isLocked: said['locked'].isTrue,
    );
  }

  static WebFilm _film(Json said, Uri url, Uri page) {
    final isSame = url.origin == page.origin, cookie = said['cookie'].string ?? '';
    return WebFilm(
      url: url.removeFragment(),
      kind: WebKind.values.asNameMap()[said['kind'].string] ?? WebKind.file,
      isLive: said['live'].isTrue,
      headers: {
        'User-Agent': said['agent'].string ?? '',
        // Чужому адресу браузер полный путь страницы не говорит, только сайт.
        'Referer': isSame ? '${page.removeFragment()}' : '${page.origin}/',
        if (!isSame && said['pulled'].isTrue) 'Origin': page.origin,
        if (cookie.isNotEmpty) 'Cookie': cookie,
      },
    );
  }

  /// `null` — видео есть, а адреса у него нет.
  final WebFilm? film;

  /// Страница самого плеера, а не та, в которую он вложен.
  final Uri page;
  final String title;
  final Duration at;

  /// Под защитой от копирования: ключ есть только у самого браузера.
  final bool isLocked;

  String get site => page.host.replaceFirst('www.', '');

  /// Номер ролика, если это YouTube: такой телевизор открывает сам, как из ленты, без рекламы.
  String? get youTube => videoIdFrom('$page'.replaceFirst('youtube-nocookie.com', 'youtube.com'));

  bool get canSend => youTube != null || film != null;
}
