/// Цвета и шрифт PDF-книги. Ветка AppKit нужна только тестам на Mac.
#if canImport(UIKit)
import UIKit
typealias BookFont = UIFont
typealias BookColor = UIColor
let bookLabelColor = UIColor.label
let bookSecondaryLabelColor = UIColor.secondaryLabel
let bookPageColor = UIColor(red: 0.965, green: 0.965, blue: 0.98, alpha: 1)
let bookSurfaceColor = UIColor.white
let bookAccentColor = UIColor(red: 1, green: 0.231, blue: 0.188, alpha: 1)
let bookAccentSoftColor = UIColor(red: 1, green: 0.925, blue: 0.918, alpha: 1)
#elseif canImport(AppKit)
import AppKit
typealias BookFont = NSFont
typealias BookColor = NSColor
let bookLabelColor = NSColor.labelColor
let bookSecondaryLabelColor = NSColor.secondaryLabelColor
let bookPageColor = NSColor(deviceRed: 0.965, green: 0.965, blue: 0.98, alpha: 1)
let bookSurfaceColor = NSColor.white
let bookAccentColor = NSColor(deviceRed: 1, green: 0.231, blue: 0.188, alpha: 1)
let bookAccentSoftColor = NSColor(deviceRed: 1, green: 0.925, blue: 0.918, alpha: 1)
#endif
