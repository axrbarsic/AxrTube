import Foundation
import Testing
@testable import WebStage

/// Настоящие списки: `AXR_LISTS=<папка со списками> swift test --filter RealLists`. Система должна принять все правила.
@Suite("Настоящие списки", .enabled(if: ProcessInfo.processInfo.environment["AXR_LISTS"] != nil)) @MainActor
struct RealListsTests {
    @Test func systemTakesAllRules() async throws {
        let folder = try #require(ProcessInfo.processInfo.environment["AXR_LISTS"]), start = Date()
        #expect(await WebShield.shared.prepare(folder: folder))
        let parts = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasPrefix("rules-") }
        print("правила приняты: \(WebShield.shared.rules.count) из \(parts.count), секунд \(Date().timeIntervalSince(start))")
        #expect(WebShield.shared.rules.count == parts.count)
    }
}
