#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import AxrTubeCore

/// «Журнал»: что пошло не так за последние дни.
struct JournalView: View {
    @State private var problems: [JournalRecord] = []
    @State private var files: [URL] = []
    @State private var note = ""
    @State private var isClearing = false
    @State private var isNoting = false
    @State private var isChoosing = false
    @State private var cloud = JournalCloud.shared

    var body: some View {
        List {
            Section {
                Button("Отметить проблему", systemImage: "flag") { isNoting = true }
                ShareLink("Поделиться журналом", items: files).disabled(files.isEmpty)
                Button("Очистить журнал", systemImage: "trash", role: .destructive) { isClearing = true }
            } footer: {
                Text("Приложение само записывает сбои, замирания экрана, отказы сети и загрузок. Записи хранятся 14 дней на этом iPhone. В них нет паролей и ключей, но есть номера открытых роликов.")
            }
            Section {
                if let name = cloud.folderName {
                    LabeledContent("Копия", value: name)
                    if cloud.isFailing { Text("Последняя копия не записалась").foregroundStyle(.red) }
                    Button("Не сохранять копию", role: .destructive) { cloud.turnOff() }
                } else {
                    Button("Выбрать папку для копии", systemImage: "folder.badge.plus") { isChoosing = true }
                }
            } footer: {
                Text("Выберите папку в iCloud Drive, и сжатая копия журнала будет появляться в ней сама.")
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
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { answer in
            if case .success(let folder) = answer { cloud.choose(folder) }
        }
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
