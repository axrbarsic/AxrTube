import '../core/json.dart';
import '../feed/video_reader.dart';

/// Шапка страницы канала.
class Channel {
  const Channel({required this.id, required this.title, this.picture, this.about, this.description});

  factory Channel.fromMap(Map<String, Object?> map) => Channel(
    id: '${map['id']}',
    title: '${map['title']}',
    picture: map['picture'] is String ? Uri.tryParse(map['picture']! as String) : null,
  );

  final String id, title;
  final Uri? picture;

  Map<String, Object?> toMap() => {'id': id, 'title': title, if (picture != null) 'picture': '$picture'};

  Channel withPicture(Uri? found) => Channel(id: id, title: title, picture: found ?? picture, about: about);

  /// Большой аватар весит десятки килобайт, а кружок на экране не больше 60 точек.
  static Uri small(Uri picture) =>
      Uri.parse('$picture'.replaceFirst(RegExp('=s[0-9]+'), '=s176').replaceAll('-no-rj', '-rj'));

  /// Подписки из бокового меню телевизора, по алфавиту и без повторов.
  static List<Channel> guide(Json response) {
    final found = <String, Channel>{};
    for (final entry in response.all('guideEntryRenderer')) {
      final id = entry.at(['navigationEndpoint', 'browseEndpoint', 'browseId']).string ?? '';
      // Кроме каналов, в меню лежат «Главная», «В тренде» и подобное.
      if (!id.startsWith('UC') && !id.startsWith('@')) continue;
      final picture = entry['thumbnail'].picture ?? entry['thumbnailDetails'].picture ?? entry['icon'].picture;
      found.putIfAbsent(
        id,
        () => Channel(id: id, title: entry['formattedTitle'].text ?? entry['title'].text ?? '', picture: picture),
      );
    }
    return _byName(found.values);
  }

  /// Запасной путь: авторы роликов из ленты подписок. Картинок там нет, за ними нужен отдельный запрос.
  static List<Channel> authors(Json response) {
    final found = <String, Channel>{};
    for (final card in response.all('tileRenderer')) {
      final id = VideoReader.tileChannelId(card) ?? '';
      if (card['contentType'].string != 'TILE_CONTENT_TYPE_VIDEO') continue;
      if (!id.startsWith('UC') && !id.startsWith('@')) continue;
      final owner = VideoReader.tileOwner(card);
      // У совместного ролика берём только того автора, на которого подписаны.
      final name = owner['runs'].list
          .where((run) => run.at(['navigationEndpoint', 'browseEndpoint', 'browseId']).string == id)
          .firstOrNull;
      found.putIfAbsent(id, () => Channel(id: id, title: name?['text'].string ?? owner.text ?? ''));
    }
    return _byName(found.values);
  }

  static List<Channel> _byName(Iterable<Channel> channels) =>
      [...channels]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

  /// Каналы из результатов поиска.
  static List<Channel> found(Json response) {
    final found = <String, Channel>{};
    for (final card in response['contents'].all('channelRenderer')) {
      final id = card['channelId'].string ?? '';
      if (id.isEmpty) continue;
      // В первом поле теперь имя «@…», а число подписчиков во втором.
      final about = [
        card['subscriberCountText'].text,
        card['videoCountText'].text,
      ].nonNulls.where((text) => text.isNotEmpty).join(' • ');
      found.putIfAbsent(
        id,
        () => Channel(
          id: id,
          title: card['title'].text ?? '',
          picture: card['thumbnail'].picture,
          about: about.isEmpty ? null : about,
        ),
      );
    }
    return [...found.values];
  }

  /// Первые слова автора о канале.
  final String? description;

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
      description: about['description'].string?.trim(),
      about: old['subscriberCountText'].text ?? (parts.isEmpty ? null : parts.join(' • ')),
    );
  }
}

/// Что человек думает о ролике.
enum Rating {
  none,
  like,
  dislike;

  static Rating? _named(String? status) => switch (status) {
    'LIKE' => like,
    'DISLIKE' => dislike,
    'INDIFFERENT' => none,
    _ => null,
  };

  /// Рядом с роликом бывают кнопки соседних: сначала ищем ту, что названа его именем.
  static Rating? read(Json page, String videoId) {
    for (final button in page.all('likeButtonRenderer')) {
      if (button.at(['target', 'videoId']).string != videoId) continue;
      if (_named(button['likeStatus'].string) case final found?) return found;
    }
    Rating? rating;
    page.walk((name, value) {
      if (name == 'likeStatus') {
        rating = _named(value.string);
      } else if (name == 'segmentedLikeDislikeButtonRenderer') {
        bool isOn(String name) => value.at([name, 'toggleButtonRenderer', 'isToggled']).isTrue;
        rating = isOn('likeButton') ? like : (isOn('dislikeButton') ? dislike : none);
      }
      return rating != null;
    });
    return rating;
  }
}
