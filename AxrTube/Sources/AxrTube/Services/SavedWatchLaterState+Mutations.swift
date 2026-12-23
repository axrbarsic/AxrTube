import Foundation
import AxrTubeCore

extension SavedWatchLaterState {
    /// One worker per ID, one last intent. Even while an old request is on the
    /// wire an inverse intent is accepted. No authenticated request crosses a
    /// sign-out/account-generation boundary.
    func request(_ id: String, video: Video?) {
        let snapshot = auth()
        activate(snapshot)
        guard isCurrent(snapshot), !id.isEmpty, remote != nil else { return }
        desired[id] = Intent(version: nextVersion(), video: video)
        mutationErrors[id] = nil
        run(id, snapshot: snapshot)
    }

    func retryFailed() {
        let snapshot = auth()
        guard isCurrent(snapshot) else { return }
        for id in Array(mutationErrors.keys) where desired[id] != nil { run(id, snapshot: snapshot) }
    }

    func waitForMutation(_ id: String) async { await workers[id]?.task.value }

    private func run(_ id: String, snapshot: AuthSessionSnapshot) {
        guard workers[id] == nil, let remote else { return }
        let operation = UUID()
        let task = Task { @MainActor in
            defer { if self.workers[id]?.id == operation { self.workers[id] = nil } }
            await remote.applyAuthSnapshot(snapshot)
            var present: Bool?
            while self.isCurrent(snapshot), !Task.isCancelled, let intent = self.desired[id] {
                do {
                    // Reconcile before the first operation and after ambiguity,
                    // including identifying items on pages not downloaded by UI.
                    if present == nil {
                        present = try await remote.watchLaterContains(videoId: id, expectedAuthGeneration: snapshot.generation)
                    }
                    guard self.isCurrent(snapshot), !Task.isCancelled else { return }
                    guard self.desired[id]?.version == intent.version else { continue }
                    let adding = intent.video != nil
                    if present != adding {
                        if adding { try await remote.addToWatchLater(videoId: id, expectedAuthGeneration: snapshot.generation) }
                        else { try await remote.removeFromWatchLater(videoId: id, expectedAuthGeneration: snapshot.generation) }
                        guard self.isCurrent(snapshot), !Task.isCancelled else { return }
                        present = adding
                    }
                    if self.desired[id]?.version == intent.version {
                        self.acknowledge(id, intent)
                        self.desired[id] = nil; self.mutationErrors[id] = nil
                    }
                } catch {
                    guard self.isCurrent(snapshot), !Task.isCancelled else { return }
                    present = nil
                    if self.desired[id]?.version == intent.version {
                        // The server could have committed before the connection
                        // died. Retain intent; Retry reads membership before write.
                        self.mutationErrors[id] = error
                        return
                    }
                    // If a newer opposite intent arrived during the same error,
                    // reconcile exactly that intent rather than replaying the old one.
                }
            }
        }
        workers[id] = (operation, task)
    }
}
