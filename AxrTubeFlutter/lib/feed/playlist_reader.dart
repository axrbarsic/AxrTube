import '../core/json.dart';
import 'video.dart';

/// Плейлисты из библиотеки. Каждый становится карточкой с пометкой «это плейлист».
abstract final class PlaylistReader {
  static List<Video> playlists(Json response) {
    final found = <String, Video>{};
    response.walk((name, value) {
      final playlist = switch (name) {
        'playlistRenderer' || 'gridPlaylistRenderer' || 'compactPlaylistRenderer' => _card(value),
        'tileRenderer' => _tile(value),
        _ => null,
      };
      if (playlist != null) found.putIfAbsent(playlist.id, () => playlist);
      return playlist != null;
    });
    // «Смотреть позже» есть у каждого, но в ответе встречается не всегда.
    return [if (!found.containsKey('WL')) _make('WL', 'Смотреть позже', null, null), ...found.values];
  }

  static Video _make(String id, String title, String? count, Uri? picture) =>
      Video(id: id, title: title, channel: count == null ? '' : 'Роликов: $count', picture: picture, isPlaylist: true);

  static Video? _card(Json card) {
    final id = card['playlistId'].string, title = card['title'].text;
    if (id == null || title == null) return null;
    final count = card['videoCount'].string ?? RegExp(r'\d+').firstMatch(card['videoCountText'].text ?? '')?.group(0);
    return _make(id, title, count, card['thumbnails'].list.firstOrNull?.picture ?? card['thumbnail'].picture);
  }

  /// Плитка плейлиста ведёт на страницу «VL» и его номер.
  static Video? _tile(Json card) {
    final title = card.at(['metadata', 'tileMetadataRenderer', 'title']).text;
    final page = card['onSelectCommand'].first('browseEndpoint')['browseId'].string;
    if (title == null || page == null || !page.startsWith('VL')) return null;
    final picture = card.at(['header', 'tileHeaderRenderer', 'thumbnail']).picture ?? card['thumbnail'].picture;
    return _make(page.substring(2), title, null, picture);
  }
}
