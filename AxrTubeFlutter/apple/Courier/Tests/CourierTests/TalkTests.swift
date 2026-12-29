import Foundation
import Testing
@testable import Courier

@Suite(.serialized) struct TalkTests {
    @Test func папкаСПодпапкамиДоходитЦеликом() async throws {
        let rig = try Rig()
        let photo = Rig.noise(3_000_000), text = Data(String(repeating: "строка текста ", count: 40000).utf8)
        try rig.write("Отпуск/день 1/море.jpg", photo)
        try rig.write("Отпуск/заметки.txt", text)
        try rig.write("Отпуск/пусто.dat", Data())
        try rig.write("Отпуск/.DS_Store", Data("x".utf8))
        try FileManager.default.createDirectory(at: rig.from.appending(path: "Отпуск/пустая"), withIntermediateDirectories: true)
        let tool = try rig.write("Отпуск/run.sh", Data("echo".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        for n in 0..<300 { try rig.write("Отпуск/мелочь/\(n).txt", Data("файл \(n)".utf8)) }
        let (sent, got) = await rig.pass([rig.from.appending(path: "Отпуск")])
        #expect(sent == nil)
        #expect(try got.get().map(\.lastPathComponent) == ["Отпуск"])
        #expect(rig.read("Отпуск/день 1/море.jpg") == photo)
        #expect(rig.read("Отпуск/заметки.txt") == text)
        #expect(rig.read("Отпуск/пусто.dat") == Data())
        #expect(rig.read("Отпуск/мелочь/299.txt") == Data("файл 299".utf8))
        #expect(rig.read("Отпуск/.DS_Store") == nil)
        #expect(FileManager.default.isExecutableFile(atPath: rig.target.appending(path: "Отпуск/run.sh").path))
        #expect(FileManager.default.fileExists(atPath: rig.target.appending(path: "Отпуск/пустая").path))
        #expect(rig.inboxIsEmpty())
    }

    @Test func послеОбрываПродолжаетСТогоЖеМеста() async throws {
        let rig = try Rig()
        var all: [String: Data] = [:]
        for n in 0..<8 { all["Дом/\(n)/файл.bin"] = Rig.noise(20_000_000) }
        for (path, data) in all { try rig.write(path, data) }
        let chosen = [rig.from.appending(path: "Дом")]
        var had: Int64 = 0
        for cut in [30_000_000, 75_000_000, 120_000_000] as [Int64] {
            let (sent, got) = await rig.pass(chosen, cutAt: cut)
            #expect(sent == .lost)
            #expect(got == .failure(.lost))
            #expect(rig.read("Дом/0/файл.bin") == nil, "наполовину готовую папку человек не видит")
            #expect(rig.progress.first! >= had, "ничего не потеряно")
            had = rig.progress.last!
            rig.progress = []
        }
        let (sent, got) = await rig.pass(chosen)
        #expect(sent == nil && (try? got.get()) != nil)
        #expect(rig.progress.first! > 100_000_000, "докачали только остаток")
        for (path, data) in all { #expect(rig.read(path) == data) }
    }

    @Test func изменённыйФайлИдётЗаново() async throws {
        let rig = try Rig()
        let place = try rig.write("видео.bin", Rig.noise(40_000_000))
        _ = await rig.pass([place], cutAt: 15_000_000)
        let fresh = Rig.noise(41_000_000)
        try fresh.write(to: place)
        rig.progress = []
        let (sent, _) = await rig.pass([place])
        #expect(sent == nil && rig.progress.first == 0)
        #expect(rig.read("видео.bin") == fresh)
    }

    @Test func испорченноеНачалоНеСклеивается() async throws {
        let rig = try Rig()
        let data = Rig.noise(40_000_000), place = try rig.write("видео.bin", data)
        _ = await rig.pass([place], cutAt: 15_000_000)
        let parts = rig.inbox.appending(path: rig.id).appending(path: "parts")
        let part = parts.appending(path: try #require(FileManager.default.contentsOfDirectory(atPath: parts.path).first))
        let file = try FileHandle(forWritingTo: part)
        try file.write(contentsOf: Data(repeating: 0, count: 4096))
        try file.close()
        let (sent, _) = await rig.pass([place])
        #expect(sent == nil && rig.read("видео.bin") == data)
    }

    @Test func чужогоНеСлышноАОтказПонятен() async throws {
        let rig = try Rig(), place = try rig.write("a.txt", Data("a".utf8))
        let (stranger, _) = await rig.pass([place], word: "наш", other: "чужой")
        #expect(stranger != nil && rig.read("a.txt") == nil)
        rig.welcomes = nil
        #expect(await rig.pass([place]).sent?.text == "На другом устройстве отказались принять")
        rig.welcomes = "pass"
        rig.room = 100 << 20
        #expect(await rig.pass([place]).sent == Trouble("Не хватает места на принимающем устройстве", isFinal: true))
    }

    @Test func имяЗанято() async throws {
        let rig = try Rig(), place = try rig.write("a.txt", Data("новое".utf8))
        try Data("старое".utf8).write(to: rig.target.appending(path: "a.txt"))
        _ = await rig.pass([place])
        #expect(rig.read("a.txt") == Data("старое".utf8) && rig.read("a 2.txt") == Data("новое".utf8))
    }

    @Test func опасныеИменаНеПроходят() {
        for path in ["../a", "a/../../b", "/etc/x", "a//b", "", "a/.", "a\0"] { #expect(!Cargo.isSafe(path)) }
        #expect(Cargo.isSafe("Папка/.скрытый/имя..txt"))
    }

    @Test func сжимаетсяТолькоПолезное() throws {
        let text = Data(String(repeating: "одинаковые слова ", count: 9000).utf8)
        var page = Packing(Item(path: "a.txt", size: 9999, time: 0)), photo = Packing(Item(path: "a.jpg", size: 9999, time: 0))
        let packed = page.pack(text), jpeg = photo.pack(text), noise = page.pack(Rig.noise(200_000)), small = try #require(packed)
        #expect(small.count < text.count / 20 && jpeg == nil && noise == nil)
        #expect(Packing.unpack(withUnsafeBytes(of: UInt32(text.count).bigEndian) { Data($0) } + small) == text)
        #expect(Packing.unpack(Data([0, 0, 9, 9]) + small) == nil)
    }
}
