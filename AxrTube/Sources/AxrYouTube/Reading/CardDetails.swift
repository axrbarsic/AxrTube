import Foundation

/// Метки поверх превью: длительность, прямой эфир, сколько просмотрено.
struct Marks {
    let duration: TimeInterval?
    let styles: Set<String>
    let progress: Double?
    let isMembersOnly: Bool

    init(_ overlays: JSON) {
        let times = overlays.list.map { $0["thumbnailOverlayTimeStatusRenderer"] }.filter(\.exists)
        duration = times.lazy.compactMap { $0["text"].text }.first.flatMap(Wording.duration)
        styles = Set(times.compactMap { $0["style"].string })
        progress = overlays.list.lazy
            .compactMap { $0["thumbnailOverlayResumePlaybackRenderer", "percentDurationWatched"].double }.first.map { $0 / 100 }
        isMembersOnly = overlays.list.contains { $0["thumbnailOverlayMembershipBadgeRenderer"].exists }
    }
}

/// Просмотры и дата из строк ТВ-карточки. YouTube переставляет их между строками
/// и сокращает («39K», «5h ago»), а полную форму кладёт в подпись доступности,
/// поэтому разбор опирается на смысл текста, а не на номер строки.
struct TileDetails: Equatable, Sendable {
    private(set) var views: Int?
    private(set) var published: String?
    private(set) var isUpcoming = false
    /// Ролик только для спонсоров канала: без подписки он не запустится.
    private(set) var isMembersOnly = false

    init(_ info: JSON) {
        isMembersOnly = info["badges"].list.map { $0["metadataBadgeRenderer"] }.contains {
            $0["icon", "iconType"].string?.hasPrefix("MEMBERS") == true
                || $0["label"].string?.lowercased().contains("member") == true
        }
        for (row, line) in info["lines"].list.enumerated() {
            for (column, item) in line["lineRenderer", "items"].list.enumerated() {
                // Первым стоит название канала: в нём могут быть и цифры, и «ago».
                if row == 0, column == 0 { continue }
                let label = item["lineItemRenderer", "text"]
                guard let shown = label.text else { continue }
                let full = label["accessibility", "accessibilityData", "label"].string ?? shown
                // «5 views • 2 days ago» одной надписью.
                let halves = shown.split(separator: "•").map { $0.trimmingCharacters(in: .whitespaces) }
                if halves.count == 2, Wording.isViewCount(halves[0]), Wording.isAge(halves[1]) {
                    (views, published) = (views ?? Wording.number(halves[0]), published ?? halves[1])
                    continue
                }
                if shown.lowercased().contains("members only") {
                    isMembersOnly = true
                } else if Wording.isAge(full), !Wording.isViewCount(full) {
                    published = published ?? full
                } else if Wording.premiereDate(shown) != nil {
                    (published, isUpcoming) = (published ?? shown, true)
                } else if views == nil, row > 0 || Wording.isViewCount(full) {
                    views = Wording.number(shown)
                }
            }
        }
    }
}

/// То же для новых карточек сайта. На странице канала названия канала в них нет,
/// и первой строкой сразу идут просмотры.
struct LockupDetails {
    private(set) var channel: String?
    private(set) var views: Int?
    private(set) var published: String?

    init(_ rows: JSON) {
        for (row, line) in rows.list.enumerated() {
            for (column, part) in line["metadataParts"].list.enumerated() {
                guard let shown = part["text"].text else { continue }
                let full = part["accessibilityLabel"].string ?? shown
                // У курсов в поиске сюда попадает всё описание целиком.
                guard shown.count < 80 else { continue }
                let isViews = Wording.isViewCount(full)
                if row == 0, column == 0, !isViews, !Wording.isAge(full) {
                    channel = shown
                } else if Wording.isAge(full), !isViews {
                    published = published ?? full
                } else if views == nil, isViews {
                    views = Wording.number(shown)
                }
            }
        }
    }
}
