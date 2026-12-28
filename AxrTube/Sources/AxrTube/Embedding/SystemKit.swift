#if os(macOS)
import AppKit

public typealias SystemView = NSView
public typealias SystemColor = NSColor
typealias SystemImage = NSImage

extension NSView {
    /// Как в UIKit: у окна на Mac слой надо попросить отдельно.
    var backgroundColor: NSColor? {
        get { layer?.backgroundColor.flatMap(NSColor.init(cgColor:)) }
        set { wantsLayer = true; layer?.backgroundColor = newValue?.cgColor }
    }
}

extension NSView.AutoresizingMask {
    static let flexibleWidth = NSView.AutoresizingMask.width
    static let flexibleHeight = NSView.AutoresizingMask.height
}
#elseif os(iOS)
import UIKit

public typealias SystemView = UIView
public typealias SystemColor = UIColor
typealias SystemImage = UIImage
#endif
