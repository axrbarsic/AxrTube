import '../core/json.dart';
import 'wording.dart';

/// Метки поверх обложки: длительность, эфир, сколько просмотрено.
class Marks {
  Marks(Json overlays) {
    for (final overlay in overlays.list) {
      final time = overlay['thumbnailOverlayTimeStatusRenderer'];
      if (time['text'].text case final text?) duration ??= Wording.duration(text);
      if (time['style'].string case final style?) styles.add(style);
      final watched = overlay.at(['thumbnailOverlayResumePlaybackRenderer', 'percentDurationWatched']).number;
      if (watched != null) progress ??= watched / 100;
      isMembersOnly |= overlay['thumbnailOverlayMembershipBadgeRenderer'].exists;
    }
  }

  Duration? duration;
  final styles = <String>{};
  double? progress;
  bool isMembersOnly = false;
}

/// Просмотры и дата из строк ТВ-карточки. YouTube переставляет их между строками,
/// поэтому разбор опирается на смысл текста, а не на номер строки.
class TileDetails {
  TileDetails(Json info) {
    isMembersOnly = info['badges'].list
        .map((badge) => badge['metadataBadgeRenderer'])
        .any(
          (badge) =>
              (badge.at(['icon', 'iconType']).string ?? '').startsWith('MEMBERS') ||
              (badge['label'].string ?? '').toLowerCase().contains('member'),
        );
    for (final (row, line) in info['lines'].list.indexed) {
      for (final (column, item) in line.at(['lineRenderer', 'items']).list.indexed) {
        final label = item.at(['lineItemRenderer', 'text']), shown = label.text;
        // Первым стоит название канала: в нём могут быть и цифры, и «ago».
        if (row == 0 && column == 0) {
          channel = shown ?? '';
        } else if (shown != null) {
          _read(shown, label.at(['accessibility', 'accessibilityData', 'label']).string ?? shown, row);
        }
      }
    }
  }

  void _read(String shown, String full, int row) {
    // «5 views • 2 days ago» одной надписью.
    final halves = shown.split('•').map((half) => half.trim()).toList();
    if (halves.length == 2 && Wording.isViewCount(halves[0]) && Wording.isAge(halves[1])) {
      views ??= Wording.number(halves[0]);
      published ??= halves[1];
    } else if (shown.toLowerCase().contains('members only')) {
      isMembersOnly = true;
    } else if (Wording.isAge(full) && !Wording.isViewCount(full)) {
      published ??= full;
    } else if (Wording.isPremiere(shown)) {
      published ??= shown;
      isUpcoming = true;
    } else if (row > 0 || Wording.isViewCount(full)) {
      views ??= Wording.number(shown);
    }
  }

  String channel = '';
  int? views;
  String? published;
  bool isUpcoming = false;

  /// Без подписки спонсора такой ролик не запустится.
  bool isMembersOnly = false;
}

/// То же для новых карточек сайта. На странице канала его названия в них нет.
class LockupDetails {
  LockupDetails(Json rows) {
    for (final (row, line) in rows.list.indexed) {
      for (final (column, part) in line['metadataParts'].list.indexed) {
        final shown = part['text'].text;
        // У курсов в поиске сюда попадает всё описание целиком.
        if (shown == null || shown.length >= 80) continue;
        final full = part['accessibilityLabel'].string ?? shown;
        final isViews = Wording.isViewCount(full), isAge = Wording.isAge(full);
        if (row == 0 && column == 0 && !isViews && !isAge) {
          channel = shown;
        } else if (isAge && !isViews) {
          published ??= full;
        } else if (isViews) {
          views ??= Wording.number(shown);
        }
      }
    }
  }

  String channel = '';
  int? views;
  String? published;
}
