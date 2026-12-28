import Cocoa
import FlutterMacOS

/// Главное окно. Фильм можно бросить в любое его место.
final class MainFlutterWindow: NSWindow {
    private var bridges: [AnyObject] = []

    override func awakeFromNib() {
        let screen = FlutterViewController()
        contentViewController = screen
        setContentSize(NSSize(width: 1280, height: 820))
        contentMinSize = NSSize(width: 900, height: 600)
        center()
        setFrameAutosaveName("AxrTube")
        collectionBehavior.insert(.fullScreenPrimary)
        title = "AxrTube"
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        styleMask.insert(.fullSizeContentView)
        backgroundColor = .black
        isReleasedWhenClosed = false

        let messenger = screen.engine.binaryMessenger
        func news(_ name: String) -> NewsStream {
            let stream = NewsStream()
            FlutterEventChannel(name: name, binaryMessenger: messenger).setStreamHandler(stream)
            return stream
        }
        FlutterMethodChannel(name: "axrtube/device", binaryMessenger: messenger)
            .setMethodCallHandler { DeviceBridge.shared.obey($0, $1) }
        FlutterMethodChannel(name: "axrtube/window", binaryMessenger: messenger)
            .setMethodCallHandler { [weak self] call, result in
                let isOn = call.arguments as? Bool ?? false
                if call.method == "dark" {
                    NSApp.appearance = NSAppearance(named: isOn ? .darkAqua : .aqua)
                    self?.backgroundColor = isOn ? .black : .white
                } else {
                    self?.setFullScreen(isOn)
                }
                result(nil)
            }
        FlutterEventChannel(name: "axrtube/gifts", binaryMessenger: messenger).setStreamHandler(gifts)
        let states = news("axrtube/player/state"), wide = news("axrtube/window/wide")
        let player = PlayerBridge(screen.registrar(forPlugin: "AxrTube"), states)
        DeviceBridge.shared.player = player
        // Окошко рисует сама система, приложение под ним остаётся обычным: сообщать экранам нечего.
        bridges = [player, StreamBridge(messenger), Beacon(news("axrtube/beacon")), news("axrtube/floating"), wide]
        for (name, isWide) in [(NSWindow.willEnterFullScreenNotification, true), (NSWindow.willExitFullScreenNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: self, queue: .main) { _ in wide.say(isWide) }
        }

        registerForDraggedTypes([.fileURL, .URL, .string])
        super.awakeFromNib()
    }

    private func setFullScreen(_ isOn: Bool) {
        if styleMask.contains(.fullScreen) != isOn { toggleFullScreen(nil) }
    }

    private var gifts: NewsStream? { (NSApp.delegate as? AppDelegate)?.gifts }

    @objc func draggingEntered(_: any NSDraggingInfo) -> NSDragOperation { .copy }

    @objc func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let board = sender.draggingPasteboard
        if let url = (board.readObjects(forClasses: [NSURL.self]) as? [URL])?.first {
            gifts?.say(url.isFileURL ? url.path : url.absoluteString)
        } else if let text = board.string(forType: .string) {
            gifts?.say(text)
        } else {
            return false
        }
        return true
    }
}
