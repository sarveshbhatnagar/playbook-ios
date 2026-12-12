import PlaybookKit
import SwiftUI

/// The web app's palette (EdgeLedger.tsx `C`): warm near-black, gold accent.
enum Theme {
    static let bg = Color(hex: 0x14120E)
    static let panel = Color(hex: 0x1B1811)
    static let border = Color(hex: 0x2C2718)
    static let border2 = Color(hex: 0x3A3320)
    static let gold = Color(hex: 0xE8C15A)
    static let text = Color(hex: 0xEDE7D9)
    static let text2 = Color(hex: 0xD8D0BE)
    static let muted = Color(hex: 0xB5AB95)
    static let dim = Color(hex: 0x8C8371)
    static let green = Color(hex: 0x8FB573)
    static let olive = Color(hex: 0x8FAE8B)
    static let red = Color(hex: 0xD9695F)
    static let orange = Color(hex: 0xD99A5F)

    static func grade(_ g: String) -> Color {
        switch g {
        case "A": return Color(hex: 0x8FB573)
        case "B": return Color(hex: 0xB4C173)
        case "C": return Color(hex: 0xE8C15A)
        case "D": return Color(hex: 0xD99A5F)
        case "F": return Color(hex: 0xD9695F)
        default: return dim
        }
    }

    static func risk(_ r: String) -> Color {
        switch r {
        case "low": return green
        case "medium": return orange
        case "high": return red
        default: return dim
        }
    }

    static func mono(_ size: CGFloat = 12, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static func serif(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

/// Tag colours per playbook type (TYPES in EdgeLedger.tsx).
extension PlaybookType {
    var color: Color {
        switch self {
        case .options: return Color(hex: 0xE8C15A)
        case .optionsSwing: return Color(hex: 0x8FAE8B)
        case .stocks: return Color(hex: 0x8FB573)
        case .stocksSwing: return Color(hex: 0xD99A5F)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
