import Foundation

/// Produces a stream-source summary suitable for public unified logs.
/// Query values, paths, cookies and signed CDN tokens are deliberately omitted.
public enum PlaybackURLDiagnostics {
    public static func safeSummary(_ url: URL?) -> String {
        guard let url else { return "none" }

        let scheme = url.scheme?.lowercased() ?? "unknown"
        let rawHost = url.host?.lowercased() ?? "none"
        let host: String
        if rawHost == "youtube.com" || rawHost.hasSuffix(".youtube.com") {
            host = "youtube.com"
        } else if rawHost == "googlevideo.com" || rawHost.hasSuffix(".googlevideo.com") {
            host = "googlevideo.com"
        } else if rawHost == "googleapis.com" || rawHost.hasSuffix(".googleapis.com") {
            host = "googleapis.com"
        } else if scheme == "file" {
            host = "local"
        } else {
            host = "other"
        }

        let ext = url.pathExtension.lowercased()
        let queryNames = Set(URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.map { $0.name.lowercased() } ?? [])
        var flags: [String] = []
        for name in ["rqh", "pot", "spc", "expire", "n", "sig", "signature"] where queryNames.contains(name) {
            flags.append(name)
        }

        let extPart = ext.isEmpty ? "none" : ext
        let flagPart = flags.isEmpty ? "none" : flags.joined(separator: ",")
        return "scheme=\(scheme) host=\(host) ext=\(extPart) queryFlags=\(flagPart)"
    }
}
