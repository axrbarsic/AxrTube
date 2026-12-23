import Foundation
import AxrTubeCore

extension Video {
    /// One catalog entry can also have distinct audio and video downloads.
    /// Metadata changes do not require replacing a player item; source changes do.
    func hasSamePlaybackSource(as other: Video) -> Bool {
        guard id == other.id, localMediaKind == other.localMediaKind else { return false }
        return localFileURL?.standardizedFileURL == other.localFileURL?.standardizedFileURL
    }
}
