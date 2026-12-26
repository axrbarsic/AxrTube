import '../core/json.dart';
import 'card_details.dart';
import 'video.dart';
import 'wording.dart';

/// Карточка ролика → [Video]. У YouTube несколько поколений карточек, и в одном
/// ответе встречаются разные; каждое описано своей функцией.
abstract final class VideoReader {
  static const readers = <String, Video? Function(Json)>{
    'videoRenderer': classic,
    'gridVideoRenderer': classic,
    'compactVideoRenderer': classic,
    'playlistVideoRenderer': classic,
    'tileRenderer': tile,
    'reelItemRenderer': reel,
    'lockupViewModel': lockup,
    'shortsLockupViewModel': shorts,
  };

  /// Метка SHORTS попадается и на длинных роликах, сама по себе она ничего не доказывает.
  static const _longestShort = Duration(minutes: 3);

  static Video? classic(Json card) {
    final id = card['videoId'].string;
    if (id == null) return null;
    final owner = card['ownerText'].exists ? card['ownerText'] : card['shortBylineText'];
    final marks = Marks(card['thumbnailOverlays']);
    final length = card['lengthText'].text;
    final duration = (length == null ? null : Wording.duration(length)) ?? marks.duration;
    final views = card['viewCountText'].text ?? card['shortViewCountText'].text;
    return Video(
      id: id,
      title: card['title'].text ?? card['headline'].text ?? '',
      channel: owner.text ?? '',
      channelId: owner['runs'].list.firstOrNull?.at(['navigationEndpoint', 'browseEndpoint', 'browseId']).string,
      duration: duration,
      views: views == null ? null : Wording.number(views),
      published: card['publishedTimeText'].text ?? card['dateText'].text ?? Wording.ageIn(card),
      isLive: card['badges'].list.any(
        (badge) => badge.at(['metadataBadgeRenderer', 'style']).string == 'BADGE_STYLE_TYPE_LIVE_NOW',
      ),
      isShort:
          card.at(['navigationEndpoint', 'reelWatchEndpoint']).exists ||
          marks.styles.contains('SHORTS') && (duration ?? Duration.zero) <= _longestShort,
      channelPicture:
          card.at(['channelThumbnailSupportedRenderers', 'channelThumbnailWithLinkRenderer', 'thumbnail']).picture ??
          card['channelThumbnail'].picture,
      progress: marks.progress,
    );
  }

  static Video? tile(Json card) {
    if (!const {'TILE_CONTENT_TYPE_VIDEO', 'TILE_CONTENT_TYPE_REEL'}.contains(card['contentType'].string)) return null;
    final watch = _action(card, 'watchEndpoint'), reel = _action(card, 'reelWatchEndpoint');
    final id = reel['videoId'].string ?? watch['videoId'].string ?? card['contentId'].string;
    if (id == null) return null;

    final info = card.at(['metadata', 'tileMetadataRenderer']);
    final marks = Marks(card.at(['header', 'tileHeaderRenderer', 'thumbnailOverlays'])), details = TileDetails(info);
    if (marks.isMembersOnly || details.isMembersOnly) return null;
    return Video(
      id: id,
      title: info['title'].text ?? '',
      channel: details.channel,
      channelId: tileChannelId(card),
      duration: marks.duration,
      views: details.views,
      published: details.published,
      isLive: marks.styles.contains('LIVE'),
      isUpcoming: details.isUpcoming,
      isShort: reel.exists || marks.styles.contains('SHORTS') || card['style'].string == 'TILE_STYLE_YTLR_SHORTS',
      isMovie: _isMovie(card),
      progress: marks.progress,
    );
  }

  /// Действие по нажатию YouTube кладёт в одно из четырёх мест.
  static Json _action(Json card, String name) =>
      [
        for (final place in [card['onSelectCommand'], card['navigationEndpoint']]) ...[
          place[name],
          place['innertubeCommand'][name],
        ],
      ].where((found) => found.exists).firstOrNull ??
      const Json(null);

  /// Если канала нет в самой ссылке, его имя «@…» есть в подписи к меню.
  static String? tileChannelId(Json card) =>
      _action(card, 'watchEndpoint')['channelId'].string ??
      _action(card, 'browseEndpoint')['browseId'].string ??
      card
          .at(['onLongPressCommand', 'showMenuCommand', 'subtitle'])
          .text
          ?.split(RegExp(r'\s+'))
          .where((word) => word.startsWith('@'))
          .firstOrNull;

  /// Подпись автора на карточке телевизора.
  static Json tileOwner(Json card) =>
      card
          .at(['metadata', 'tileMetadataRenderer', 'lines'])
          .list
          .firstOrNull
          ?.at(['lineRenderer', 'items'])
          .list
          .firstOrNull
          ?.at(['lineItemRenderer', 'text']) ??
      const Json(null);

  /// У фильма из каталога есть ценник, возрастной рейтинг или своя страница `MV…`.
  static bool _isMovie(Json card) =>
      card
          .all('metadataBadgeRenderer')
          .any((badge) => const {'BADGE_STYLE_TYPE_YPC', 'BADGE_STYLE_TYPE_MEDIA'}.contains(badge['style'].string)) ||
      card.all('browseEndpoint').any((page) => (page['browseId'].string ?? '').startsWith('MV'));

  static Video? reel(Json card) {
    final id = card['videoId'].string;
    if (id == null) return null;
    final owner = card['ownerText'].exists ? card['ownerText'] : card['shortBylineText'];
    final views = card['viewCountText'].text;
    return Video(
      id: id,
      title: card['headline'].text ?? '',
      channel: owner.text ?? '',
      channelId: card.at(['navigationEndpoint', 'reelWatchEndpoint', 'channelId']).string,
      views: views == null ? null : Wording.number(views),
      isShort: true,
    );
  }

  static Video? shorts(Json card) {
    final id = card.at(['onTap', 'innertubeCommand', 'reelWatchEndpoint', 'videoId']).string;
    if (id == null || id.isEmpty) return null;
    final views = card.at(['overlayMetadata', 'secondaryText']).text;
    return Video(
      id: id,
      title: card.at(['overlayMetadata', 'primaryText']).text ?? '',
      views: views == null ? null : Wording.number(views),
      isShort: true,
    );
  }

  static Video? lockup(Json card) {
    final action = card.at(['rendererContext', 'commandContext', 'onTap', 'innertubeCommand']);
    final watch = action['watchEndpoint'], reel = action['reelWatchEndpoint'];
    final id = reel['videoId'].string ?? watch['videoId'].string;
    if (id == null) return null;
    final info = card.at(['metadata', 'lockupMetadataViewModel']);
    final details = LockupDetails(info.at(['metadata', 'contentMetadataViewModel', 'metadataRows']));
    final badges = card['contentImage'].all('thumbnailBadgeViewModel');
    final watched = card['contentImage'].first('thumbnailOverlayProgressBarViewModel')['startPercent'].number;
    return Video(
      id: id,
      title: info['title'].text ?? '',
      channel: details.channel,
      channelId: info
          .all('browseEndpoint')
          .map((page) => page['browseId'].string)
          .where((id) => id?.startsWith('UC') ?? false)
          .firstOrNull,
      duration: badges.map((badge) => Wording.duration(badge['text'].string ?? '')).nonNulls.firstOrNull,
      views: details.views,
      published: details.published ?? Wording.ageIn(info) ?? card.first('publishedDateText').text,
      channelPicture: info['image'].first('avatarViewModel')['image'].picture,
      isLive: badges.any((badge) => (badge['badgeStyle'].string ?? '').contains('LIVE')),
      isShort: reel.exists,
      isMovie:
          card['contentType'].string == 'LOCKUP_CONTENT_TYPE_MOVIE' ||
          info
              .all('badgeViewModel')
              .any((badge) => const {'BADGE_COMMERCE', 'BADGE_MEDIA'}.contains(badge['badgeStyle'].string)),
      progress: watched == null ? null : watched / 100,
    );
  }
}
