import Observation
import AxrTubeCore

/// Каналы над роликами в результатах поиска.
@MainActor
@Observable
final class ChannelSearchModel {
    private var channels: [Channel] = []
    private var loadedQuery: String?
    private var wantedQuery: String?
    private(set) var hasFailed = false

    func channels(for query: String?) -> [Channel] {
        query != nil && query == loadedQuery ? channels : []
    }

    func isSearching(_ query: String?) -> Bool { query != nil && query != loadedQuery }

    func reset() {
        channels = []
        loadedQuery = nil
        wantedQuery = nil
        hasFailed = false
    }

    func load(_ query: String, api: InnerTubeAPI) async {
        wantedQuery = query
        do {
            let found = try await api.searchChannels(query: query)
            guard !Task.isCancelled, wantedQuery == query else { return }
            channels = found
            hasFailed = false
        } catch {
            guard !Task.isCancelled, wantedQuery == query else { return }
            hasFailed = true
        }
        loadedQuery = query
    }
}
