#if os(iOS)
import SwiftUI
import AxrTubeCore

/// «Журнал»: что пошло не так за последние дни.
struct JournalView: View {
    @State private var problems: [JournalRecord] = []
    @State private var files: [URL] = []
    @State private var note = ""
    @State private var isClearing = false
    @State private var isNoting = false
    @AppStorage(JournalCloud.settingKey) private var sendsToCloud = true

    var body: some View {
        List {
            Section {
                Button("Отметить проблему", systemImage: "flag") { isNoting = true }
                ShareLink("Поделиться журналом", items: files).disabled(files.isEmpty)
                Toggle("Копия в iCloud", isOn: $sendsToCloud)
                Button("Очистить журнал", systemImage: "trash", role: .destructive) { isClearing = true }
            } footer: {
                Text("Приложение само записывает сбои, замирания экрана, отказы сети и загрузок. Записи хранятся 14 дней на этом iPhone. В них нет паролей и ключей, но есть номера открытых роликов. Сжатая копия уходит только в ваш личный iCloud.")
            }
            Section("Последние ошибки") {
                if problems.isEmpty { Text("Ошибок не записано").foregroundStyle(.secondary) }
                ForEach(problems.indices, id: \.self) { row(problems[$0]) }
            }
        }
        .navigationTitle("Журнал")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
        .alert("Что случилось?", isPresented: $isNoting) {
            TextField("Несколько слов", text: $note)
            Button("Записать") {
                Journal.shared.add(.mark, "User", note.isEmpty ? "отмечено без описания" : note)
                note = ""
                JournalCloud.shared.send(isUrgent: true)
                Task { await reload() }
            }
            Button("Отмена", role: .cancel) { note = "" }
        } message: {
            Text("Отметка встанет в журнал рядом с тем, что происходило в эту минуту.")
        }
        .confirmationDialog("Очистить журнал?", isPresented: $isClearing, titleVisibility: .visible) {
            Button("Очистить", role: .destructive) {
                Journal.shared.clear()
                Task {
                    await JournalCloud.shared.clear()
                    await reload()
                }
            }
        }
    }

    private func row(_ record: JournalRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(record.at, format: .dateTime.day().month().hour().minute())
                Spacer()
                Text(record.area)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Text(record.text + (record.times.map { " (ещё \($0))" } ?? "")).font(.footnote)
        }
        .textSelection(.enabled)
    }

    /// Файлы могут занимать мегабайты: читаем не на главном потоке.
    private func reload() async {
        (problems, files) = await Task.detached {
            (Journal.shared.recent(200) { $0.level != .notice }, Journal.shared.files())
        }.value
    }
}
#endif
