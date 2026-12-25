import Foundation

/// Замер обычного дела для сравнения с версией на Flutter: она пишет такие же строки, а сводит их
/// `Tools/compare_apps.py`. Имена дел в обеих версиях одни и те же.
package struct Fact: Sendable {
    private static let log = AppLog(category: "Fact")
    private let name: String
    private let began = Date()

    package init(_ name: String) { self.name = name }

    package var text: String { "[fact] \(name): \(Int(-began.timeIntervalSinceNow * 1000)) мс" }
    package func finish(isFine: Bool = true) { Self.log.notice(isFine ? text : "[fact] \(name): отказ") }
}
