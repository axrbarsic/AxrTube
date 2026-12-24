import '../core/json.dart';

/// Шапка страницы канала.
class Channel {
  const Channel({required this.id, required this.title, this.picture, this.about});

  final String id, title;
  final Uri? picture;

  /// Подписчики и число роликов словами YouTube.
  final String? about;

  /// `id` нужен, если сама страница его не назвала.
  static Channel read(Json page, String id) {
    final old = page.at(['header', 'c4TabbedHeaderRenderer']), fresh = page.at(['header', 'pageHeaderRenderer']);
    final model = fresh.at(['content', 'pageHeaderViewModel']),
        about = page.at(['metadata', 'channelMetadataRenderer']);
    final rows = model.at(['metadata', 'contentMetadataViewModel', 'metadataRows']).list;
    final parts = [
      for (final part in rows.expand((row) => row['metadataParts'].list))
        if (part['text'].text case final text? when !text.startsWith('@')) text,
    ];
    final ownId = about['externalId'].string ?? '';
    return Channel(
      id: ownId.startsWith('UC') ? ownId : id,
      title: old['title'].string ?? fresh['pageTitle'].string ?? model['title'].text ?? about['title'].string ?? '',
      picture:
          old['avatar'].picture ?? model['image'].first('avatarViewModel')['image'].picture ?? about['avatar'].picture,
      about: old['subscriberCountText'].text ?? (parts.isEmpty ? null : parts.join(' • ')),
    );
  }
}

/// Что YouTube знает о связи человека с роликом: подписка на канал и лайк.
class Relation {
  const Relation({this.channelId, this.isSubscribed = false, this.isLiked = false});

  final String? channelId;
  final bool isSubscribed, isLiked;

  static Relation read(Json page) {
    final button = page.all('subscribeButtonRenderer').where((button) => button['channelId'].exists).firstOrNull;
    var isLiked = false, isFound = false;
    page.walk((name, value) {
      if (isFound) return true;
      if (name == 'likeStatus' && value.string != null) {
        (isFound, isLiked) = (true, value.string == 'LIKE');
      } else if (name == 'segmentedLikeDislikeButtonRenderer') {
        (isFound, isLiked) = (true, value.at(['likeButton', 'toggleButtonRenderer', 'isToggled']).isTrue);
      }
      return isFound;
    });
    return Relation(
      channelId: button?['channelId'].string,
      isSubscribed: button?['subscribed'].isTrue ?? false,
      isLiked: isLiked,
    );
  }
}
