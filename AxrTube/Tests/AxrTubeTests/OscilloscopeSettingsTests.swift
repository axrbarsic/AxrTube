import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

struct OscilloscopeSettingsTests {
    @Test func persistenceAndLegacyDefault() throws {
        let legacy = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(!legacy.oscilloscopeEnabled)
        var settings = AppSettings()
        settings.oscilloscopeEnabled = true
        let restored = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(restored.oscilloscopeEnabled)
    }
}
