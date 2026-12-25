import '../feed/video.dart';
import '../feed/wording.dart';

typedef RssVideo = ({DateTime date, Video video});

class RssProblem implements Exception {
  const RssProblem(this.text);
  final String text;

  @override
  String toString() => text;
}

/// Разбор ленты канала и ссылки на неё.
abstract final class RssReader {
  static final _channel = RegExp(r'^UC[\w-]{22}$');

  /// Номер канала из ссылки на него или на его ленту.
  static String? channelOf(String link) {
    final text = link.trim(), address = Uri.tryParse(text.contains('://') ? text : 'https://$text');
    if (address == null || !RegExp(r'(^|\.)youtube\.com$').hasMatch(address.host)) return null;
    final parts = address.pathSegments;
    final id = switch (parts) {
      ['channel', final id, ...] => id,
      ['feeds', 'videos.xml'] => address.queryParameters['channel_id'],
      _ => null,
    };
    return id != null && _channel.hasMatch(id) ? id : null;
  }

  /// Последние 15 роликов с точной датой.
  static (String, List<RssVideo>) read(String xml, String channelId, DateTime now) {
    final entries = xml.split('<entry>'), title = _tag(entries.first, 'name') ?? _tag(entries.first, 'title');
    if (title == null) throw const RssProblem('Это не лента канала');
    final videos = <RssVideo>[];
    for (final entry in entries.skip(1)) {
      final id = _tag(entry, 'yt:videoId'), date = DateTime.tryParse(_tag(entry, 'published') ?? '');
      if (id == null || date == null) continue;
      final views = RegExp(r'<media:statistics[^>]*views="(\d+)"').firstMatch(entry)?.group(1);
      videos.add((
        date: date,
        video: Video(
          id: id,
          title: _tag(entry, 'title') ?? '',
          channel: _tag(entry, 'name') ?? title,
          channelId: channelId,
          views: views == null ? null : int.parse(views),
          published: Wording.ago(now.difference(date)),
        ),
      ));
    }
    return (title, videos);
  }

  static String? _tag(String text, String name) {
    final found = RegExp('<$name(?: [^>]*)?>([^<]*)</$name>').firstMatch(text)?.group(1);
    return found == null ? null : _plain(found.trim());
  }

  static String _plain(String text) => text
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');
}
