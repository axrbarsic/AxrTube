import Cocoa
import Courier
import FlutterMacOS

/// Окна Mac для передачи файлов и пункт «Отправить через AxrTube» в меню Finder. Принятое ложится в «Загрузки».
@MainActor
final class ParcelDesk: NSObject {
    private var activity: NSObjectProtocol?
    private var sound: NSSound?
    private var bridge: CourierBridge?

    init(_ messenger: any FlutterBinaryMessenger, _ news: NewsStream) {
        super.init()
        bridge = CourierBridge(
            messenger, news, name: Self.name, home: .applicationSupportDirectory.appending(path: "app.axrtube.mac/courier"),
            target: .downloadsDirectory,
            .init(pick: Self.pick, show: Self.show, open: { if !NSWorkspace.shared.open($0) { Self.show([$0]) } },
                  work: { [weak self] in self?.keep($0 != nil) },
                  chime: { [weak self] in self?.chime($0) })
        )
        NSApp.servicesProvider = self
    }

    /// Finder с уже выделенным файлом; саму папку «Загрузки» просто открываем.
    private static func show(_ places: [URL]) {
        if places == [.downloadsDirectory] { NSWorkspace.shared.open(places[0]) } else { NSWorkspace.shared.activateFileViewerSelecting(places) }
    }

    /// Род компьютера без имени владельца: его видят все в сети.
    private static let name: String = {
        let own = Host.current().localizedName ?? ""
        return ["MacBook", "iMac", "Mac mini", "Mac Studio", "Mac Pro"].first { own.localizedCaseInsensitiveContains($0) } ?? "Mac"
    }()

    private static func pick(_: String, _ done: @escaping ([URL], Bool) -> Void) {
        let panel = NSOpenPanel()
        (panel.canChooseDirectories, panel.canChooseFiles, panel.allowsMultipleSelection) = (true, true, true)
        panel.message = "Файлы и папки для отправки"
        panel.begin { if $0 == .OK { done(panel.urls, false) } }
    }

    /// Окно может быть закрыто другими: значок в Dock подпрыгнет.
    private func chime(_ file: URL) {
        sound = NSSound(contentsOf: file, byReference: true)
        sound?.play()
        if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
    }

    private func keep(_ isMoving: Bool) {
        if isMoving, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Идёт передача файлов")
        } else if !isMoving, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }

    /// Правая кнопка в Finder. Имя записано в Info.plist.
    @objc func sendFiles(_ board: NSPasteboard, userData _: String, error _: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] else { return }
        NSApp.activate()
        NSApp.windows.first { $0 is MainFlutterWindow }?.makeKeyAndOrderFront(nil)
        CourierBridge.offer(urls)
    }
}
