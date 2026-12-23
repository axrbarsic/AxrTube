#if os(iOS)
import SwiftUI
import AxrTubeCore

/// «Хранилище»: everything the app keeps on the phone in one place — saved
/// videos and the viewing cache — with one cache limit.
struct YTStorageSettingsView: View {
    @Environment(SettingsStore.self) private var store
    @State private var library = PinnedStreamLibrary.shared
    @State private var cacheBytes: Int64 = 0
    @State private var confirmCache = false

    static let limits = [1024, 2048, 4096, 8192, 16384]

    var body: some View {
        @Bindable var store = store
        List {
            Section {
                row("Сохранённое", library.totalBytes, icon: "bookmark.fill", tint: YTColor.cached)
                row("Кэш просмотра", cacheBytes, icon: "clock.arrow.circlepath", tint: .orange)
                ClearDownloadsButton(finished: { cacheBytes = await StreamSegmentCache.shared.totalBytes() }) {
                    Label("Очистить всё скачанное", systemImage: "trash")
                }
                .disabled(library.totalBytes + cacheBytes == 0)
            } header: {
                Text("Занято · \(Self.format(library.totalBytes + cacheBytes))")
            }

            Section {
                Picker("Лимит кэша просмотра", selection: $store.settings.offlineStorageLimitMB) {
                    ForEach(Self.limits, id: \.self) { Text("\($0 / 1024) ГБ").tag($0) }
                }
                Button("Очистить кэш просмотра", role: .destructive) { confirmCache = true }
                    .disabled(cacheBytes == 0)
            } footer: {
                Text("Пока ты смотришь, ролик докачивается целиком, чтобы играть без сети. Когда кэш упирается в лимит, первыми удаляются давно просмотренные ролики. На телефоне всегда остаётся не меньше 3 ГБ свободного места. Сохранённое вами в лимит не входит и само не удаляется.")
            }

        }
        .navigationTitle("Хранилище")
        .navigationBarTitleDisplayMode(.inline)
        .task { cacheBytes = await StreamSegmentCache.shared.totalBytes() }
        .confirmationDialog("Очистить кэш просмотра?", isPresented: $confirmCache, titleVisibility: .visible) {
            Button("Очистить", role: .destructive) {
                Task {
                    await HLSCachingProxy.shared.clearCache()
                    cacheBytes = await StreamSegmentCache.shared.totalBytes()
                }
            }
        }
    }

    private func row(_ title: String, _ bytes: Int64, icon: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 24)
            Text(title)
            Spacer()
            Text(Self.format(bytes)).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
#endif
