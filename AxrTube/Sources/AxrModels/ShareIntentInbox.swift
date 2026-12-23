import Foundation

/// One file per user action so the extension can add work while the app is
/// acknowledging an older item. Neither process rewrites the other's inbox.
public struct ShareIntentInbox: Sendable {
    /// Общая папка приложения и «Поделиться». Имя зависит от подписи, поэтому задаётся при сборке.
    public static let appGroup = Bundle.main.object(forInfoDictionaryKey: "AxrAppGroup") as? String ?? "group.axrtube"

    public enum Kind: String, Codable, Sendable {
        case openVideo, watchLater, enqueueVideo, subscribeRSS
    }

    public struct Intent: Codable, Equatable, Sendable {
        public let id: UUID
        public let kind: Kind
        public let value: String
        public let createdAt: Date
        public fileprivate(set) var watchLaterAttempted: Bool?
        public fileprivate(set) var watchLaterAccountID: String?
    }

    public enum Failure: Error, Equatable {
        case appGroupUnavailable
        case invalidPayload
        case conflictingIntent
    }

    private let directory: URL

    package init(directory: URL) { self.directory = directory }

    public static func shared() throws -> Self {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
        else { throw Failure.appGroupUnavailable }
        return .init(directory: container.appendingPathComponent("ShareIntentInbox", isDirectory: true))
    }

    @discardableResult
    public func submit(_ kind: Kind, value: String, id: UUID = UUID(), createdAt: Date = Date()) throws -> Intent {
        guard let value = Self.validatedValue(kind, value) else { throw Failure.invalidPayload }
        let destination = file(for: id)
        if FileManager.default.fileExists(atPath: destination.path) {
            guard let existing = read(destination), existing.kind == kind, existing.value == value
            else { throw Failure.conflictingIntent }
            return existing
        }
        let intent = Intent(id: id, kind: kind, value: value, createdAt: createdAt)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try write(intent)
        return intent
    }

    public func pending() throws -> [Intent] {
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        return files.compactMap(read).sorted {
            if $0.createdAt == $1.createdAt { return $0.id.uuidString < $1.id.uuidString }
            return $0.createdAt < $1.createdAt
        }
    }

    /// Persist before a remote side effect; retries can now reconcile an
    /// ambiguous result by looking for the video before adding it again.
    public func markWatchLaterAttempt(_ intent: Intent, accountID: String?) throws {
        guard intent.kind == .watchLater else { throw Failure.invalidPayload }
        var attempted = intent
        attempted.watchLaterAttempted = true
        attempted.watchLaterAccountID = intent.watchLaterAccountID ?? accountID
        try write(attempted)
    }

    public func acknowledge(_ intent: Intent) throws {
        do {
            try FileManager.default.removeItem(at: file(for: intent.id))
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // A repeated acknowledgement should not fail.
        }
    }

    /// A bare ID (not a URL fragment or path) shared with the external deeplink.
    public static func isValidVideoID(_ value: String) -> Bool {
        value.utf8.count == 11 && isURLSafeASCII(value)
    }

    /// Normalizes subscriptions to one authenticated YouTube origin and a
    /// single channel identifier. Tracking/other parameters aren't retained.
    public static func canonicalRSSFeedURL(from url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.user == nil, url.password == nil, url.port == nil,
              let host = url.host?.lowercased(),
              ["youtube.com", "www.youtube.com", "m.youtube.com"].contains(host)
        else { return nil }
        let channelID: String?
        if url.path == "/feeds/videos.xml" {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let matches = items.filter { $0.name == "channel_id" }
            channelID = matches.count == 1 ? matches.first?.value : nil
        } else {
            let parts = url.path.split(separator: "/")
            channelID = parts.count == 2 && parts[0] == "channel" ? String(parts[1]) : nil
        }
        guard let channelID, channelID.hasPrefix("UC"), channelID.utf8.count == 24,
              isURLSafeASCII(channelID)
        else { return nil }
        return RSSFeedInfo.feedURL(for: channelID)
    }

    private static func isURLSafeASCII(_ value: String) -> Bool {
        value.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }

    private static func validatedValue(_ kind: Kind, _ value: String) -> String? {
        switch kind {
        case .openVideo, .watchLater, .enqueueVideo:
            return isValidVideoID(value) ? value : nil
        case .subscribeRSS:
            return URL(string: value).flatMap(canonicalRSSFeedURL)?.absoluteString
        }
    }

    private func file(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    private func write(_ intent: Intent) throws {
        try JSONEncoder().encode(intent).write(to: file(for: intent.id), options: .atomic)
    }

    private func read(_ file: URL) -> Intent? {
        guard file.pathExtension == "json",
              let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
              let metadata = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              metadata.isRegularFile == true, let size = metadata.fileSize, size <= 4096,
              let data = try? Data(contentsOf: file),
              let intent = try? JSONDecoder().decode(Intent.self, from: data),
              intent.id == id, Self.validatedValue(intent.kind, intent.value) == intent.value
        else { return nil }
        return intent
    }
}
