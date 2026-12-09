// Colours from Fleet's core palette (fleetdm.com/handbook/company/brand), used the macOS way:
// every colour adapts to light and dark mode, buttons keep the system accent, and system fonts stay.
// Fleet Green is left out on purpose, and levels use calm Fleet Black tones rather than alarm red.
import AppKit
import SwiftUI

enum Fleet {
    private static func hex(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }

    // Fleet Black 100, 75, 50, 25 and 10; Off-white; Light blue and Lighter blue.
    static let black100 = hex(0x192147), black75 = hex(0x515774), black50 = hex(0x8B8FA2)
    static let black25 = hex(0xC5C7D1), black10 = hex(0xE2E4EA), offWhite = hex(0xF9FAFC)
    static let lightBlue = hex(0xD3E8F3), lighterBlue = hex(0xE8F1F6)

    /// Level colours: darker means more access in light mode, brighter in dark mode.
    static let levelLow = dynamic(light: black50, dark: black75)
    static let levelMedium = dynamic(light: black75, dark: black50)
    static let levelHigh = dynamic(light: black100, dark: black10)

    static let windowBackground = dynamic(light: offWhite, dark: .windowBackgroundColor)
    static let cardBackground = dynamic(light: .white, dark: .controlBackgroundColor)
    static let cardBorder = dynamic(light: black10, dark: NSColor.white.withAlphaComponent(0.09))
    /// Callouts and highlighted rows: Fleet's lighter blue, or a deep Fleet Black tint in dark mode.
    static let callout = dynamic(light: lighterBlue, dark: black100.withAlphaComponent(0.55))
    static let calloutEdge = dynamic(light: lightBlue, dark: black75)
}
