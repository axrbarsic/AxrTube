#if os(iOS)
import Foundation
import Observation
import AxrTubeCore
import os

private let shareInboxLog = Logger(subsystem: appSubsystem, category: "ShareInbox")

/// The containing app is the only consumer. Local work does not wait for
/// YouTube or a sign-in; Watch Later is FIFO within the current account.
@Observable
@MainActor
public final class ShareIntentCoordinator {
    public struct Notice: Identifiable {
        public let id = UUID()
        public let title: String
        public let message: String
        public let canRetry: Bool
    }

    public var notice: Notice?

    @ObservationIgnored private let api: InnerTubeAPI
    @ObservationIgnored private let auth: AuthService
    @ObservationIgnored private let openVideo: @MainActor (Video) -> Void
    @ObservationIgnored private var active = false
    @ObservationIgnored private var migrated = false
    @ObservationIgnored private var localTask: Task<Void, Never>?
    @ObservationIgnored private var remoteTask: Task<Void, Never>?
    @ObservationIgnored private var localRequested = false
    @ObservationIgnored private var remoteRequested = false
    @ObservationIgnored private var reported: Set<String> = []

    public init(api: InnerTubeAPI, auth: AuthService, openVideo: @escaping @MainActor (Video) -> Void) {
        self.api = api
        self.auth = auth
        self.openVideo = openVideo
    }

    public func setActive(_ isActive: Bool) {
        active = isActive
        if isActive { requestProcessing() }
    }

    public func authDidChange() {
        if auth.authSnapshot.phase == .signedIn { requestProcessing() }
    }

    public func retry() {
        reported.removeAll()
        requestProcessing()
    }

    /// The intent URL is only a wake-up hint. It cannot create an operation,
    /// inject a video ID, or acknowledge another item directly.
    public func handleOpenURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == AppLink.scheme,
              url.host?.lowercased() == "share"
        else { return false }
        if url.user == nil, url.password == nil, url.port == nil,
           url.query == nil, url.fragment == nil,
           url.pathComponents.count == 2,
           UUID(uuidString: url.lastPathComponent) != nil {
            requestProcessing()
        }
        return true
    }

    private func requestProcessing() {
        guard active, let inbox = try? ShareIntentInbox.shared() else { return }
        if !migrated { migrated = migrateLegacyIntents(to: inbox) }

        localRequested = true
        if localTask == nil {
            localTask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer { self.localTask = nil }
                while self.active && self.localRequested {
                    self.localRequested = false
                    await self.consumeLocal(inbox)
                }
            }
        }

        remoteRequested = true
        if remoteTask == nil {
            remoteTask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer { self.remoteTask = nil }
                while self.active && self.remoteRequested {
                    self.remoteRequested = false
                    await self.consumeWatchLater(inbox)
                }
            }
        }
    }

    private func consumeLocal(_ inbox: ShareIntentInbox) async {
        guard let intents = pending(in: inbox) else { return }
        var queueFull = false
        for intent in intents where intent.kind != .watchLater {
            guard active else { return }
            do {
                switch intent.kind {
                case .openVideo:
                    // A reopen is more disruptive than leaving a click
                    // undelivered after a crash in this synchronous window.
                    try inbox.acknowledge(intent)
                    openVideo(Video(id: intent.value, title: "", channelTitle: ""))
                case .enqueueVideo:
                    if queueFull { continue }
                    let video = Video(id: intent.value, title: "", channelTitle: "")
                    guard await CurrentQueueStore.shared.ensureAppended(video) else {
                        queueFull = true
                        report(.queueFull, intent: intent)
                        continue
                    }
                    try inbox.acknowledge(intent)
                case .subscribeRSS:
                    guard let feedURL = URL(string: intent.value) else { continue }
                    let title = RSSFeedInfo.channelId(from: feedURL).map { "Channel \($0)" } ?? "RSS Feed"
                    await RSSFeedStore.shared.add(RSSFeedInfo(title: title, feedURL: feedURL))
                    try inbox.acknowledge(intent)
                case .watchLater:
                    continue
                }
            } catch {
                shareInboxLog.error("Could not acknowledge share action")
                report(.storage, intent: intent)
                return
            }
        }
    }

    private func consumeWatchLater(_ inbox: ShareIntentInbox) async {
        guard let intents = pending(in: inbox) else { return }
        for intent in intents where intent.kind == .watchLater {
            guard active else { return }
            guard auth.authSnapshot.phase == .signedIn else {
                if auth.authSnapshot.phase == .signedOut { report(.signIn, intent: intent) }
                return
            }
            do {
                // May wait for a freshly refreshed token on cold launch.
                let validToken = try await auth.validAccessToken()
                let snapshot = auth.authSnapshot
                guard active, snapshot.phase == .signedIn, snapshot.accessToken == validToken else { return }
                if intent.watchLaterAttempted == true,
                   intent.watchLaterAccountID == nil || intent.watchLaterAccountID != auth.accountID {
                    // Do not hand a previously attempted write to a different
                    // or unverified account. Unattempted items can still be processed.
                    report(.otherAccount, intent: intent)
                    continue
                }
                let accountID = auth.accountID
                await api.applyAuthSnapshot(snapshot)
                guard active, auth.authSnapshot.generation == snapshot.generation else { return }

                // Check before writing, including after a timeout or a crash
                // that occurred between remote confirmation and local ack.
                let alreadySaved = try await api.watchLaterContains(
                    videoId: intent.value, expectedAuthGeneration: snapshot.generation
                )
                guard active, auth.authSnapshot.generation == snapshot.generation else { return }
                if !alreadySaved {
                    try inbox.markWatchLaterAttempt(intent, accountID: accountID)
                    try await api.addToWatchLater(
                        videoId: intent.value, expectedAuthGeneration: snapshot.generation
                    )
                }
                try inbox.acknowledge(intent)
            } catch {
                guard active else { return }
                if auth.authSnapshot.phase == .signedIn { report(.remote, intent: intent) }
                // Leave the failing item in place so a later activation, token
                // recovery, or Retry can reconcile it before processing later ones.
                return
            }
        }
    }

    private func pending(in inbox: ShareIntentInbox) -> [ShareIntentInbox.Intent]? {
        do { return try inbox.pending() }
        catch {
            shareInboxLog.error("Could not read share inbox")
            report(.storage)
            return nil
        }
    }

    private func migrateLegacyIntents(to inbox: ShareIntentInbox) -> Bool {
        guard let defaults = UserDefaults(suiteName: ShareIntentInbox.appGroup) else { return false }
        // This key was written before the person selected any action. There is
        // no trustworthy way to distinguish an actual Open from a cancellation.
        defaults.removeObject(forKey: "pendingVideoID")

        let legacy: [(ShareIntentInbox.Kind, String, UUID)] = [
            (.watchLater, "pendingWatchLaterVideoID", UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))),
            (.enqueueVideo, "pendingQueueVideoID", UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2))),
            (.subscribeRSS, "pendingRSSFeedURL", UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3))),
        ]
        var succeeded = true
        for (kind, key, id) in legacy {
            guard let value = defaults.string(forKey: key) else { continue }
            do {
                try inbox.submit(kind, value: value, id: id, createdAt: .distantPast)
                defaults.removeObject(forKey: key)
            } catch ShareIntentInbox.Failure.invalidPayload {
                defaults.removeObject(forKey: key)
            } catch {
                succeeded = false
            }
        }
        return succeeded
    }

    private enum Issue: String {
        case storage, queueFull, signIn, otherAccount, remote
    }

    private func report(_ issue: Issue, intent: ShareIntentInbox.Intent? = nil) {
        let key = issue.rawValue + (intent?.id.uuidString ?? "")
        guard reported.insert(key).inserted else { return }
        let title: String
        let message: String
        switch issue {
        case .storage:
            title = "Не удалось принять присланное"
            message = "AxrTube не смог прочитать то, что прислали через «Поделиться»."
        case .queueFull:
            title = "Очередь заполнена"
            message = "Уберите что-нибудь из очереди и повторите."
        case .signIn:
            title = "Войдите, чтобы закончить"
            message = "Ролик добавится в «Смотреть позже», когда вы войдёте в аккаунт."
        case .otherAccount:
            title = "Нужен прежний аккаунт"
            message = "Ролик добавляли из другого аккаунта. Войдите в него ещё раз."
        case .remote:
            title = "Ролик ещё не добавлен"
            message = "AxrTube попробует снова, когда вы вернётесь. Можно повторить сейчас."
        }
        notice = Notice(title: title, message: message, canRetry: issue != .signIn && issue != .otherAccount)
    }
}
#endif
