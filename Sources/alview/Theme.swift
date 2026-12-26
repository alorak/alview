import AppKit
import SwiftUI

/// The colours of alpdf, light and dark.
enum Theme {
    static let canvas = dynamic(0xecf0f7, 0x0d1118)
    static let canvasDot = dynamic(0xd9e0ec, 0x1b212d)
    static let checkLight = dynamic(0xffffff, 0x7d879b)
    static let checkDark = dynamic(0xe6eaf1, 0x6f798d)

    static let surface = Color(nsColor: dynamic(0xffffff, 0x1a202c))
    static let surface2 = Color(nsColor: dynamic(0xf8fafd, 0x212937))
    static let surface3 = Color(nsColor: dynamic(0xf0f3f9, 0x2c3648))
    static let count = Color(nsColor: dynamic(0xe1e7f1, 0x3a465c))
    static let border = Color(nsColor: dynamic(0xe3e8f1, 0x2e384a))
    static let text = Color(nsColor: dynamic(0x18233a, 0xe6ebf4))
    static let text2 = Color(nsColor: dynamic(0x56647d, 0xc3cddd))
    static let muted = Color(nsColor: dynamic(0x56647b, 0xa3b0c6))
    static let faint = Color(nsColor: dynamic(0x5f6d84, 0x97a5bc))
    static let accent = Color(nsColor: dynamic(0x345ce6, 0x345ce6))
    static let accentText = Color(nsColor: dynamic(0x3157dc, 0x94aeff))
    static let accentSoft = Color(nsColor: dynamic(0xeaf0ff, 0x25345a))
    static let accentBorder = Color(nsColor: dynamic(0xccdaf8, 0x435f9f))
    static let danger = Color(nsColor: dynamic(0xbd4054, 0xff93a4))
    static let star = Color(nsColor: dynamic(0xeba100, 0xffc83d))
    static let shadow = Color(nsColor: NSColor(name: nil) {
        $0.isDark ? NSColor.black.withAlphaComponent(0.45) : NSColor(hex: 0x1a2942).withAlphaComponent(0.12)
    })

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { NSColor(hex: $0.isDark ? dark : light) }
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }
}
