import AppKit
import SwiftUI

extension Color {
    init(wallframeHex hex: String) {
        let color = NSColor(wallframeHex: hex)
        self.init(nsColor: color)
    }

    var wallframeHex: String {
        NSColor(self).wallframeHex
    }
}

extension NSColor {
    convenience init(wallframeHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let value = UInt64(cleaned, radix: 16) ?? 0
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat

        if cleaned.count == 3 {
            red = CGFloat((value >> 8) & 0xF) / 15
            green = CGFloat((value >> 4) & 0xF) / 15
            blue = CGFloat(value & 0xF) / 15
        } else {
            red = CGFloat((value >> 16) & 0xFF) / 255
            green = CGFloat((value >> 8) & 0xFF) / 255
            blue = CGFloat(value & 0xFF) / 255
        }

        self.init(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    var wallframeHex: String {
        let color = usingColorSpace(.sRGB) ?? self
        return String(
            format: "#%02X%02X%02X",
            Int(round(color.redComponent * 255)),
            Int(round(color.greenComponent * 255)),
            Int(round(color.blueComponent * 255))
        )
    }
}

