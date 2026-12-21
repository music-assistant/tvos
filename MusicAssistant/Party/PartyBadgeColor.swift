import SwiftUI

/// The party's badge colours, configured as hex strings (`#RRGGBB`).
enum PartyBadgeColor {
    /// The colour a `#RRGGBB` or `RRGGBB` string names, or `fallback` when it
    /// names none.
    static func color(hex: String, fallback: Color) -> Color {
        guard let rgb = rgb(hex: hex) else { return fallback }
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    /// The red, green and blue parts (0...1) of a `#RRGGBB` or `RRGGBB` string.
    static func rgb(hex: String) -> (red: Double, green: Double, blue: Double)? {
        let digits = hex.trimmingCharacters(in: .whitespaces)
        let trimmed = digits.hasPrefix("#") ? String(digits.dropFirst()) : digits
        guard trimmed.count == 6, let value = UInt32(trimmed, radix: 16) else { return nil }
        return (
            Double((value >> 16) & 0xFF) / 255,
            Double((value >> 8) & 0xFF) / 255,
            Double(value & 0xFF) / 255
        )
    }
}
