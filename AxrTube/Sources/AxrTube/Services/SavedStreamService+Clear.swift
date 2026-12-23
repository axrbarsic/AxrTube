import AxrTubeCore

extension SavedStreamService {
    enum Clearing { case everything, newsOnly }

    /// Убирает скачанное разом. Играющий ролик остаётся: иначе звук оборвался бы на полуслове.
    func clear(_ what: Clearing) async {
        let library = PinnedStreamLibrary.shared
        let doomed = (what == .everything ? library.entries : library.news).map(\.videoId).filter { $0 != playingID }
        for id in doomed { removeLocal(id) }
        for id in doomed { await waitForLocalOperation(id) }
        if what == .everything { await HLSCachingProxy.shared.clearCache() }
    }
}
