import Foundation
import Testing
@testable import AxrYouTube

@Suite("Почему YouTube отказал")
struct PlayerFailureTests {
    private func reason(_ status: String, _ text: String?) -> String {
        switch PlayerPlayabilityFailureClassifier.error(status: status, reason: text) {
        case .ageRestricted: "возраст"
        case .ipBlocked: "сеть"
        case .regionRestricted: "страна"
        case .signInRequired: "вход"
        case .unavailable(let shown): shown
        default: "другое"
        }
    }

    @Test(arguments: [
        ("LOGIN_REQUIRED", "Sign in to confirm your age", "возраст"), ("AGE_CHECK_REQUIRED", nil, "возраст"),
        ("LOGIN_REQUIRED", "Sign in to confirm you’re not a bot", "сеть"), ("ERROR", "Your IP has been blocked", "сеть"),
        ("ERROR", "Access via VPN is not permitted", "сеть"),
        ("UNPLAYABLE", "The uploader has not made this video available in your country", "страна"),
        ("LOGIN_REQUIRED", "Private video", "вход"), ("LOGIN_REQUIRED", nil, "вход"),
        ("ERROR", "This video is available to members only", "This video is available to members only"),
        ("ERROR", nil, "This video is unavailable (ERROR)"),
    ] as [(String, String?, String)])
    func isExplained(status: String, text: String?, expected: String) {
        #expect(reason(status, text) == expected)
    }

    @Test func blockedNetworkSuggestsTurningOffVPN() {
        #expect(APIError.ipBlocked("Your IP").errorDescription?.contains("VPN") == true)
    }
}
