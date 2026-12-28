import SwiftUI
import AppKit

// MARK: - Palette

enum Palette {
    static let paper = Color.dynamic(light: 0xF6F3EA, dark: 0x141915)
    static let sidebar = Color.dynamic(light: 0xECEfe4, dark: 0x101410)
    static let card = Color.dynamic(light: 0xFFFDF7, dark: 0x1C231E)
    static let cardSoft = Color.dynamic(light: 0xF1F2E8, dark: 0x242C26)
    static let ink = Color.dynamic(light: 0x1D2A22, dark: 0xF3F6F0)
    static let inkSecondary = Color.dynamic(light: 0x627067, dark: 0x9DAB9F)
    static let inkTertiary = Color.dynamic(light: 0x939E95, dark: 0x6D7B70)
    static let accent = Color.dynamic(light: 0x2F6B4B, dark: 0x7CC49A)
    static let accentStrong = Color.dynamic(light: 0x24573C, dark: 0x93D6AD)
    static let accentSoft = Color.dynamic(light: 0xDDE9DC, dark: 0x243B2D)
    static let accentFaint = Color.dynamic(light: 0xEDF3EA, dark: 0x1C2B22)
    static let amber = Color.dynamic(light: 0xC58A3D, dark: 0xE2B26E)
    static let amberSoft = Color.dynamic(light: 0xF5E8D3, dark: 0x3D3120)
    static let line = Color.dynamic(light: 0xE3E3D7, dark: 0x2E3832)
    static let lineStrong = Color.dynamic(light: 0xD5D7C9, dark: 0x3A463E)
    static let shadow = Color.dynamic(light: 0x1F3227, dark: 0x000000, alpha: 0.10)
    static let danger = Color.dynamic(light: 0xB44C3B, dark: 0xF08D7C)
    static let dangerSoft = Color.dynamic(light: 0xF8E6E1, dark: 0x3B2522)

    // Always-dark hero surfaces (used in both colour schemes).
    static let heroTop = Color(hex: 0x336C4D)
    static let heroBottom = Color(hex: 0x173A2A)
    static let heroTopDark = Color(hex: 0x2B5B42)
    static let heroBottomDark = Color(hex: 0x122C20)
    static let heroText = Color(hex: 0xF8F4E7)
    static let heroMuted = Color(hex: 0xC9D9CB)
    static let heroTrack = Color.white.opacity(0.14)
    static let heroGold = Color(hex: 0xF0CF8E)
    static let heroLeaf = Color(hex: 0xA8D5AB)

    static var heroGradient: LinearGradient {
        LinearGradient(
            colors: [heroTop, heroBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [Color(hex: 0x3F7C59), Color(hex: 0x26573D)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

extension Color {
    init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(nsColor: NSColor(hex: hex, alpha: alpha))
    }

    static func dynamic(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light, alpha: alpha)
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        let red = CGFloat((hex >> 16) & 0xFF) / 255
        let green = CGFloat((hex >> 8) & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        self.init(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

// MARK: - Typography

extension Font {
    static func app(_ size: CGFloat, _ weight: Font.Weight = .regular, rounded: Bool = true) -> Font {
        .system(size: size, weight: weight, design: rounded ? .rounded : .default)
    }

    static func number(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }
}

// MARK: - Formatting helpers

/// Quick choices shown in duration menus. Custom values (1–180) are also supported.
let branchMinutePresets: [Int] = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 60, 75, 90, 120]

func formatClock(_ seconds: Int) -> String {
    let total = max(0, seconds)
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
    return String(format: "%02d:%02d", minutes, secs)
}

func formatMinutes(_ seconds: Int) -> String {
    let minutes = max(0, seconds) / 60
    return "\(minutes) 分钟"
}

func formatShortMinutes(_ seconds: Int) -> String {
    let minutes = max(0, seconds) / 60
    if minutes >= 60 {
        let h = minutes / 60
        let m = minutes % 60
        return m == 0 ? "\(h) 小时" : "\(h) 小时 \(m) 分"
    }
    return "\(minutes) 分钟"
}

func clampText(_ text: String, limit: Int) -> String {
    if text.count <= limit { return text }
    return String(text.prefix(limit)) + "…"
}

extension Date {
    var zhMonthDayWeekday: String {
        formatted(.dateTime.month(.wide).day().weekday(.wide).locale(Locale(identifier: "zh_CN")))
    }

    var zhMonthDay: String {
        formatted(.dateTime.month(.wide).day().locale(Locale(identifier: "zh_CN")))
    }

    var zhWeekday: String {
        formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "zh_CN")))
    }

    var zhTime: String {
        formatted(.dateTime.hour().minute().locale(Locale(identifier: "zh_CN")))
    }
}
