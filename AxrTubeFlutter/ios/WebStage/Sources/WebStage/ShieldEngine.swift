import AxrShield
import Foundation

/// Движок блокировки рекламы Brave (adblock-rust). Собранный движок только читают, поэтому спрашивать можно из любого потока.
final class ShieldEngine: @unchecked Sendable {
    private let shield: OpaquePointer

    /// `nil` — в папке нет собранного движка.
    init?(folder: URL) {
        guard let shield = axr_shield_open(folder.path) else { return nil }
        self.shield = shield
    }

    deinit { axr_shield_close(shield) }

    /// Собрать движок и правила для системы. Возвращает, сколько вышло файлов с правилами.
    static func build(folder: URL, most: Int32) -> Int? {
        let count = axr_shield_build(folder.path, most)
        return count > 0 ? Int(count) : nil
    }

    func blocks(_ url: String, page: String, kind: String) -> Bool { axr_shield_blocks(shield, url, page, kind) }
    func page(_ url: String) -> String { text(axr_shield_page(shield, url)) }
    func names(_ about: String) -> String { text(axr_shield_names(shield, about)) }

    private func text(_ answer: UnsafeMutablePointer<CChar>?) -> String {
        guard let answer else { return "null" }
        defer { axr_shield_free(answer) }
        return String(cString: answer)
    }
}
