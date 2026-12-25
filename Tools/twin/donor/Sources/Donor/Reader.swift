import UIKit

/// Что на экране есть для человека: подпись, вид и место. Читается так же, как это делает экранный диктор.
struct Seen: Codable {
    let label: String, value: String, isButton: Bool, x, y, w, h: Double
}

/// Надпись UIKit: заголовок навигации, поле ввода. Надписи SwiftUI достаёт `Tools/twin/texts.py`.
struct Words: Codable {
    let text: String, size: Double, weight: Int, ink: [Int], alpha, x, y, w, h: Double
}

@MainActor
enum Reader {
    /// SwiftUI описывает экран, только когда кто-то его слушает.
    static func start() {
        guard let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW) else { return }
        for name in ["_AXSApplicationAccessibilitySetEnabled", "_AXSSetAutomationEnabled"] {
            guard let entry = dlsym(library, name) else { print("нет \(name)"); continue }
            unsafeBitCast(entry, to: (@convention(c) (Int32) -> Void).self)(1)
        }
    }

    static func elements(of window: UIWindow) -> [NSObject] {
        var found: [NSObject] = [], met = Set<ObjectIdentifier>()
        func walk(_ object: NSObject) {
            guard met.insert(ObjectIdentifier(object)).inserted, !object.accessibilityElementsHidden else { return }
            if let view = object as? UIView, view.isHidden || view.alpha < 0.01 { return }
            if object.isAccessibilityElement { return found.append(object) }
            var parts = (object.accessibilityElements ?? []).compactMap { $0 as? NSObject }
            if parts.isEmpty {
                let count = object.accessibilityElementCount()
                if count != NSNotFound, count > 0 { parts = (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject } }
            }
            if parts.isEmpty, let view = object as? UIView {
                parts = view.subviews.reversed()
                if let modal = parts.first(where: \.accessibilityViewIsModal) { parts = [modal] }
                parts.reverse()
            }
            parts.forEach(walk)
        }
        walk(window)
        return found
    }

    static func read(_ window: UIWindow) -> [Seen] {
        elements(of: window).compactMap { element in
            let place = window.convert(element.accessibilityFrame, from: window.screen.coordinateSpace)
            guard place.intersects(window.bounds), let label = element.accessibilityLabel, !label.isEmpty else { return nil }
            return Seen(label: label, value: element.accessibilityValue ?? "", isButton: element.accessibilityTraits.contains(.button),
                        x: place.minX, y: place.minY, w: place.width, h: place.height)
        }
    }

    static func views(_ root: UIView) -> [UIView] {
        root.isHidden || root.alpha < 0.01 ? [] : [root] + root.subviews.flatMap(views)
    }

    /// Описание экрана, которое SwiftUI готовит для Xcode; нужна переменная `SWIFTUI_VIEW_DEBUG`.
    static func descriptions(_ window: UIWindow) -> [Data] {
        let ask = NSSelectorFromString("makeViewDebugData")
        return views(window).filter { $0.responds(to: ask) }.compactMap { $0.perform(ask)?.takeUnretainedValue() as? Data }
    }

    static func labels(_ window: UIWindow) -> [Words] {
        views(window).compactMap { view in
            let (text, font, color): (String?, UIFont?, UIColor?) = switch view {
            case let label as UILabel: (label.text, label.font, label.textColor)
            case let field as UITextField: (field.text, field.font, field.textColor)
            default: (nil, nil, nil)
            }
            guard let text, !text.isEmpty, let font else { return nil }
            var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 1)
            color?.resolvedColor(with: view.traitCollection).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            let traits = font.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
            let weight = traits?[.weight] as? Double ?? 0
            let place = view.convert(view.bounds, to: window)
            return Words(text: text, size: font.pointSize, weight: weight < 0.1 ? 400 : weight < 0.27 ? 500 : weight < 0.35 ? 600 : 700,
                         ink: [red, green, blue].map { Int(($0 * 255).rounded()) }, alpha: alpha,
                         x: place.minX, y: place.minY, w: place.width, h: place.height)
        }
    }
}
