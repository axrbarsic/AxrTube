import AVFoundation
import AxrTubeCore

/// Ограничения, которыми плееру подсказывают желаемое качество.
enum QualityLimits {
    private static let peaks: [(height: Int, megabits: Double)] = [
        (360, 1.5), (480, 4), (720, 8), (1080, 15), (1440, 20), (2160, 45),
    ]

    static func peakBitRate(_ height: Int) -> Double {
        (peaks.last { $0.height <= height } ?? peaks[0]).megabits * 1_000_000
    }

    /// Что можно выбрать руками: только mp4, потому что WebM на iPhone не играет.
    static func choices(_ formats: [VideoFormat]) -> [VideoFormat] {
        func rank(_ format: VideoFormat) -> [Int] {
            [format.height, format.fps, format.mimeType.contains("avc1") ? 1 : 0, format.bitrate ?? 0]
        }
        return formats
            .filter { $0.url != nil && $0.height > 0 && $0.mimeType.hasPrefix("video/mp4") }
            .sorted { rank($1).lexicographicallyPrecedes(rank($0)) }
    }
}

extension AVPlayerItem {
    /// `nil` снимает ограничение. Ширина берётся с запасом: бывают очень широкие ролики.
    func limitQuality(to height: Int?) {
        preferredMaximumResolution = height.map { CGSize(width: $0 * 4, height: $0) } ?? .zero
        preferredPeakBitRate = height.map(QualityLimits.peakBitRate) ?? 0
    }
}
