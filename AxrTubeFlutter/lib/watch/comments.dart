import '../core/json.dart';
import '../youtube/client_profile.dart';
import '../youtube/innertube.dart';

/// Числа и даты уже оформлены YouTube: «1,2 тыс.», «2 дня назад».
class Comment {
  const Comment({
    required this.id,
    required this.author,
    required this.text,
    this.picture,
    this.likes = '',
    this.published = '',
  });

  final String id, author, text, likes, published;
  final Uri? picture;
}

/// Порядок, который предлагает YouTube: «Популярные», «Новые».
typedef CommentOrder = ({String title, String token});

/// Страница комментариев или ответов в том порядке, в каком их показывает YouTube.
class CommentsPage {
  const CommentsPage({
    this.comments = const [],
    this.next,
    this.orders = const [],
    this.replies = const {},
    this.labels = const {},
  });

  final List<Comment> comments;
  final String? next;
  final List<CommentOrder> orders;

  /// Комментарий → код загрузки ответов и подпись «12 ответов».
  final Map<String, String> replies, labels;

  static Iterable<CommentOrder> _orders(Json menu) sync* {
    for (final item in menu['subMenuItems'].list) {
      final token = item.at(['serviceEndpoint', 'continuationCommand', 'token']).string;
      if ((item['title'].string, token) case (final title?, final token?)) yield (title: title, token: token);
    }
  }

  /// «Сначала популярные» и «Сначала новые» приходят со страницей ролика, а раньше приходили с комментариями.
  static List<CommentOrder> ordersOn(Json watchPage) {
    var orders = const <CommentOrder>[];
    watchPage['engagementPanels'].walk((name, value) {
      if (name == 'sortFilterSubMenuRenderer' && orders.isEmpty) orders = [..._orders(value)];
      return orders.isNotEmpty;
    });
    return orders;
  }

  static CommentsPage read(Json response, {List<CommentOrder> known = const []}) {
    final order = <String>[], orders = <CommentOrder>[], replies = <String, String>{}, labels = <String, String>{};
    String? next;
    response['onResponseReceivedEndpoints'].walk((name, value) {
      switch (name) {
        case 'sortFilterSubMenuRenderer' when orders.isEmpty:
          orders.addAll(_orders(value));
        case 'commentThreadRenderer':
          final id =
              value.at(['commentViewModel', 'commentViewModel', 'commentId']).string ??
              value.at(['comment', 'commentRenderer', 'commentId']).string;
          if (id == null) return true;
          order.add(id);
          final answers = value.at(['replies', 'commentRepliesRenderer']);
          final more = answers['contents'].list
              .map((item) => item['continuationItemRenderer'])
              .where((item) => item.exists);
          if (more.firstOrNull case final item?) {
            if (_token(item) case final token?) replies[id] = token;
          }
          if (answers.at(['viewReplies', 'buttonRenderer', 'text']).text case final label?) labels[id] = label;
          return true;
        case 'commentViewModel':
          if (value['commentId'].string case final id?) order.add(id);
        case 'continuationItemRenderer':
          next = _token(value) ?? next;
      }
      return false;
    });
    // Сами тексты приходят отдельным списком, и его порядок ничего не значит.
    final found = {for (final comment in _comments(response)) comment.id: comment};
    final placed = {...order};
    return CommentsPage(
      comments: [for (final id in placed) ?found[id], ...found.values.where((comment) => !placed.contains(comment.id))],
      next: next,
      orders: orders.isEmpty ? known : orders,
      replies: replies,
      labels: labels,
    );
  }

  static String? _token(Json item) {
    final command = item['continuationEndpoint'].exists
        ? item['continuationEndpoint']
        : item.at(['button', 'buttonRenderer', 'command']);
    return command.at(['continuationCommand', 'token']).string;
  }

  static List<Comment> _comments(Json response) {
    final fresh = [
      for (final item in response.at(['frameworkUpdates', 'entityBatchUpdate', 'mutations']).list)
        if (item.at(['payload', 'commentEntityPayload']) case final entry when entry.exists)
          Comment(
            id: entry.at(['properties', 'commentId']).string ?? '',
            author: entry.at(['author', 'displayName']).string ?? '',
            picture: Uri.tryParse(entry.at(['author', 'avatarThumbnailUrl']).string ?? ''),
            text: entry.at(['properties', 'content']).text ?? '',
            likes: (entry.at(['toolbar', 'likeCountNotliked']).string ?? '').trim(),
            published: entry.at(['properties', 'publishedTime']).string ?? '',
          ),
    ];
    if (fresh.isNotEmpty) return fresh;
    return [
      for (final entry in response.all('commentRenderer'))
        Comment(
          id: entry['commentId'].string ?? '',
          author: entry['authorText'].text ?? '',
          picture: entry['authorThumbnail'].picture,
          text: entry['contentText'].text ?? '',
          likes: entry['voteCount'].text ?? '',
          published: entry['publishedTimeText'].text ?? '',
        ),
    ];
  }

  /// Код, по которому загружаются комментарии. Панелей на странице несколько.
  static String? tokenOn(Json page) {
    for (final item in page['engagementPanels'].list) {
      final panel = item['engagementPanelSectionListRenderer'];
      final title = panel.at(['header', 'engagementPanelTitleHeaderRenderer', 'title']).text ?? '';
      if (!'${panel['panelIdentifier'].string ?? ''}$title'.toLowerCase().contains('comment')) continue;
      final next = panel['content'].all('continuationItemRenderer').map(_token).nonNulls.firstOrNull;
      if (next != null) return next;
    }
    return null;
  }
}

class Comments {
  const Comments(this._tube);

  final InnerTube _tube;

  Future<CommentsPage> of(String videoId) async {
    final watchPage = await _tube.send('next', ClientProfile.search, {'videoId': videoId});
    final token = CommentsPage.tokenOn(watchPage);
    return token == null ? const CommentsPage() : page(token, known: CommentsPage.ordersOn(watchPage));
  }

  /// Следующая страница, другой порядок или ответы на комментарий.
  Future<CommentsPage> page(String token, {List<CommentOrder> known = const []}) async =>
      CommentsPage.read(await _tube.send('next', ClientProfile.search, {'continuation': token}), known: known);
}
