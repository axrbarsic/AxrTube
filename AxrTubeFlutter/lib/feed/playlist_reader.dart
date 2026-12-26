import '../core/json.dart';
import 'video.dart';
import 'wording.dart';

/// Плейлисты из библиотеки. Каждый становится карточкой с пометкой «это плейлист».
abstract final class PlaylistReader {
  static List<Video> playlists(Json response) {
    final found = <String, Video>{};
    response.walk((name, value) {
      final playlist = switch (name) {
        'playlistRenderer' || 'gridPlaylistRenderer' || 'compactPlaylistRenderer' => _card(value),
        'tileRenderer' => _tile(value),
        'specialCollectionRenderer' => _special(value),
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
    return _make(id, title, _count(card), card['thumbnails'].list.firstOrNull?.picture ?? card['thumbnail'].picture);
  }

  static String? _count(Json card) {
    if (card['videoCount'].integer case final count?) return '$count';
    for (final name in const ['videoCountText', 'totalCountText', 'videoCountShortText']) {
      if (Wording.number(card[name].text ?? '') case final count?) return '$count';
    }
    return null;
  }

  /// Встроенные списки: «Смотреть позже» и «Понравившиеся».
  static Video? _special(Json card) {
    final id = card['collectionId'].string;
    if (id == null) return null;
    final picture =
        card['thumbnail'].picture ??
        card.at(['thumbnail', 'collectionThumbnailRenderer', 'details']).list.firstOrNull?.picture ??
        card['thumbnailRenderer'].picture ??
        card.at(['header', 'specialCollectionHeaderRenderer', 'thumbnail']).picture;
    return _make(id, card['title'].text ?? id, _count(card), picture);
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
