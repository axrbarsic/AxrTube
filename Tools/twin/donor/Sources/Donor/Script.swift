import SwiftUI
import UIKit

/// Проходит экраны из `contracts/screens.json` и сохраняет каждый: снимок и описание.
@MainActor
struct Script {
    struct Screen: Codable { let name: String, steps: [String] }
    struct Shot: Codable { let name: String, width, height, top, bottom: Double, items: [Seen], texts: [Words] }

    nonisolated static let contracts = URL(filePath: ProcessInfo.processInfo.environment["AXR_CONTRACTS"] ?? "contracts")
    private static let output = URL(filePath: ProcessInfo.processInfo.environment["AXR_SHOTS"] ?? "shots")

    let restart: () -> Void
    /// Тема по имени: `light`, `dark`, `matrix`.
    let paint: (String) -> Void
    /// Сворачивает плеер, как кнопка поверх видео: сама она видна только после касания.
    let fold: () -> Void

    private var window: UIWindow {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)[0]
    }

    func run() async {
        do {
            let screens = try JSONDecoder().decode([Screen].self, from: Data(contentsOf: Self.contracts.appending(path: "screens.json")))
            if let scene = window.windowScene {
                scene.titlebar?.titleVisibility = .hidden
                scene.titlebar?.toolbar = nil
                scene.sizeRestrictions?.minimumSize = CGSize(width: 390, height: 844)
                scene.sizeRestrictions?.maximumSize = CGSize(width: 390, height: 844)
            }
            window.overrideUserInterfaceStyle = .light
            await wait(3)
            paint("light")
            for screen in Self.part(of: screens) {
                for step in screen.steps { await perform(step, on: screen.name) }
                await wait(1)
                try shoot(screen.name)
            }
        } catch { print("стенд: \(error)") }
        exit(0)
    }

    /// Половина экранов: стенд запускают дважды одновременно. Делить можно только там, где всё начинается заново.
    private static func part(of screens: [Screen]) -> ArraySlice<Screen> {
        guard let half = ProcessInfo.processInfo.environment["AXR_HALF"] else { return screens[...] }
        let middle = screens.count / 2
        let cut = screens.indices.filter { screens[$0].steps.first == "заново" }.min { abs($0 - middle) < abs($1 - middle) } ?? 0
        return half == "1" ? screens[..<cut] : screens[cut...]
    }

    private func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private func perform(_ step: String, on screen: String) async {
        let (verb, what) = step.firstIndex(of: " ").map { (String(step[..<$0]), String(step[step.index(after: $0)...])) } ?? (step, "")
        switch verb {
        case "нажать":
            let all = Reader.elements(of: window)
            // «А|Б»: в версиях одна и та же кнопка может называться по-разному.
            let found = what.split(separator: "|").lazy.compactMap { name in
                all.last { $0.accessibilityLabel == String(name) } ?? all.first { ($0.accessibilityLabel ?? "").contains(name) }
            }.first
            if found?.accessibilityActivate() != true { print("[\(screen)] не нажать «\(what)»: \(all.compactMap(\.accessibilityLabel).prefix(40))") }
        case "написать":
            (responder(in: window) as? UITextField)?.insertText(what)
        case "листать":
            let lists = scrolls(in: window).filter { $0.contentSize.height > $0.bounds.height }
            guard let list = lists.last, let far = Double(what) else { return print("[\(screen)] нечего листать") }
            list.contentOffset.y = min(far, list.contentSize.height - list.bounds.height + list.adjustedContentInset.bottom)
        case "назад":
            let all = Reader.elements(of: window), names = ["Назад", "Закрыть", "Готово", "Свернуть"]
            let way = names.lazy.compactMap { name in all.last { $0.accessibilityLabel == name } }.first
            if way?.accessibilityActivate() != true { print("[\(screen)] нет пути назад: \(all.compactMap(\.accessibilityLabel).prefix(40))") }
        case "заново":
            fold()
            await wait(0.6)
            window.overrideUserInterfaceStyle = .light
            restart()
            paint("light")
        case "свернуть": fold()
        case "тема":
            window.overrideUserInterfaceStyle = what == "light" ? .light : .dark
            paint(what)
        default: print("[\(screen)] незнакомый шаг «\(step)»")
        }
        await wait(1.2)
    }

    private func scrolls(in view: UIView) -> [UIScrollView] {
        [view as? UIScrollView].compactMap { $0 } + view.subviews.flatMap { scrolls(in: $0) }
    }

    private func responder(in view: UIView) -> UIView? {
        view.isFirstResponder ? view : view.subviews.lazy.compactMap { responder(in: $0) }.first
    }

    private func shoot(_ name: String) throws {
        let window = window, area = window.bounds.size, safe = window.safeAreaInsets
        let picture = UIGraphicsImageRenderer(size: area, format: { $0.scale = 3; return $0 }(UIGraphicsImageRendererFormat()))
            .pngData { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        try FileManager.default.createDirectory(at: Self.output, withIntermediateDirectories: true)
        try picture.write(to: Self.output.appending(path: "\(name).png"))
        let shot = Shot(name: name, width: area.width, height: area.height, top: safe.top, bottom: safe.bottom, items: Reader.read(window),
                        texts: Reader.labels(window))
        for (place, part) in Reader.descriptions(window).enumerated() {
            try part.write(to: Self.output.appending(path: "\(name)~\(place).debug.json"))
        }
        let coder = JSONEncoder()
        coder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try coder.encode(shot).write(to: Self.output.appending(path: "\(name).json"))
        print("снято \(name): \(shot.items.count) частей, \(area), сверху \(safe.top)")
    }
}
