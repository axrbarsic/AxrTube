import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Semantic haptic feedback")
struct HapticFeedbackPolicyTests {
    @Test("Every production action has one feedback decision")
    func completeInventory() {
        let actions = AxrHapticAction.allCases
        let decisions = actions.map(AxrHapticPolicy.feedback(for:))

        #expect(actions.count == 32)
        #expect(decisions.count == actions.count)
    }

    @Test("Navigation and value changes stay light")
    func selectionSemantics() {
        for action in [
            AxrHapticAction.tabSelection,
            .segmentSelection,
            .searchClear,
            .searchSuggestionSelection,
            .filterChange,
            .settingsToggle,
            .settingsPicker,
        ] {
            #expect(AxrHapticPolicy.feedback(for: action) == .selection)
        }
    }

    @Test("Playback and committed seek are stronger than selection")
    func transportSemantics() {
        #expect(AxrHapticPolicy.feedback(for: .playbackTransport) == .mediumImpact)
        #expect(AxrHapticPolicy.feedback(for: .seekCommit) == .mediumImpact)
    }

    @Test("Retry, destructive and completion meanings are distinct")
    func outcomeSemantics() {
        #expect(AxrHapticPolicy.feedback(for: .downloadRetry) == .warning)
        #expect(AxrHapticPolicy.feedback(for: .downloadDelete) == .rigidImpact)
        #expect(AxrHapticPolicy.feedback(for: .downloadClear) == .rigidImpact)
        #expect(AxrHapticPolicy.feedback(for: .operationSucceeded) == .success)
        #expect(AxrHapticPolicy.feedback(for: .operationFailed) == .error)
    }

    @Test("Passive rendering, scrolling and progress are not action events")
    func noPassiveEvents() {
        let names = Set(AxrHapticAction.allCases.map(\.rawValue))
        #expect(!names.contains("render"))
        #expect(!names.contains("scroll"))
        #expect(!names.contains("progress"))
        #expect(!names.contains("sliderDrag"))
    }
}
