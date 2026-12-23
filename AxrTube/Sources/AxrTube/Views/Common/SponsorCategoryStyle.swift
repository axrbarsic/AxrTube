import SwiftUI
import AxrTubeCore

/// Название и цвет вида вставки. Цвета приняты в SponsorBlock.
extension SponsorSegment.Category {
    private var style: (title: String, rgb: UInt32) {
        switch self {
        case .sponsor: ("Реклама", 0x00D400)
        case .selfPromo: ("Самореклама", 0xFFFF00)
        case .interaction: ("Просьба подписаться", 0xCC00FF)
        case .intro: ("Заставка", 0x00FFFF)
        case .outro: ("Концовка", 0x0202ED)
        case .preview: ("Анонс", 0x008FD6)
        case .filler: ("Отступление", 0x7300AB)
        case .musicOfftopic: ("Не музыка", 0xFF9900)
        case .poiHighlight: ("Главный момент", 0xFF1684)
        }
    }

    var title: String { style.title }

    var color: Color {
        let rgb = style.rgb
        return Color(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}
