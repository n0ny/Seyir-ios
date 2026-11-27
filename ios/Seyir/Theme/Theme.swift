import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

/// 6 tema. Not: renkler ve adlar Android'deki Theme.kt ile depo erişimi açılınca birebir eşitlenecek.
struct AppTheme: Identifiable, Equatable {
    let id: String
    let tr: String
    let en: String
    let bgTop: Color
    let bgBottom: Color
    let surface: Color
    let surface2: Color
    let accent: Color
    let accent2: Color
    let text: Color
    let textDim: Color
    let isDark: Bool

    var name: String { loc(tr, en) }

    var background: LinearGradient {
        LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
    }

    var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func == (a: AppTheme, b: AppTheme) -> Bool { a.id == b.id }

    static let all: [AppTheme] = [
        AppTheme(id: "gece", tr: "Gece", en: "Night",
                 bgTop: Color(hex: 0x0B1020), bgBottom: Color(hex: 0x141D3B),
                 surface: Color(hex: 0x18213D), surface2: Color(hex: 0x232E52),
                 accent: Color(hex: 0x4F8CFF), accent2: Color(hex: 0x8B5CF6),
                 text: .white, textDim: Color(hex: 0x9AA6C4), isDark: true),
        AppTheme(id: "kis", tr: "Kış", en: "Winter",
                 bgTop: Color(hex: 0x0E2233), bgBottom: Color(hex: 0x1D4059),
                 surface: Color(hex: 0x1C3A50), surface2: Color(hex: 0x264B66),
                 accent: Color(hex: 0x7FD6FF), accent2: Color(hex: 0xC9EEFF),
                 text: Color(hex: 0xF3FAFF), textDim: Color(hex: 0xA9C7D8), isDark: true),
        AppTheme(id: "sahil", tr: "Sahil", en: "Coast",
                 bgTop: Color(hex: 0x041C2C), bgBottom: Color(hex: 0x0A3349),
                 surface: Color(hex: 0x0D2E44), surface2: Color(hex: 0x14405C),
                 accent: Color(hex: 0x1FC8B0), accent2: Color(hex: 0xF2C14E),
                 text: .white, textDim: Color(hex: 0x93B4C6), isDark: true),
        AppTheme(id: "gunbatimi", tr: "Gün batımı", en: "Sunset",
                 bgTop: Color(hex: 0x1E0F1C), bgBottom: Color(hex: 0x3A1630),
                 surface: Color(hex: 0x2E1528), surface2: Color(hex: 0x431F3A),
                 accent: Color(hex: 0xFF7A59), accent2: Color(hex: 0xFFC15E),
                 text: .white, textDim: Color(hex: 0xC9A3B8), isDark: true),
        AppTheme(id: "zumrut", tr: "Zümrüt", en: "Emerald",
                 bgTop: Color(hex: 0x07140F), bgBottom: Color(hex: 0x10291F),
                 surface: Color(hex: 0x10261D), surface2: Color(hex: 0x18372A),
                 accent: Color(hex: 0x2ED47A), accent2: Color(hex: 0xB8F28B),
                 text: .white, textDim: Color(hex: 0x98BBA9), isDark: true),
        AppTheme(id: "kar", tr: "Kar (açık)", en: "Snow (light)",
                 bgTop: Color(hex: 0xF4F7FB), bgBottom: Color(hex: 0xE3EBF5),
                 surface: .white, surface2: Color(hex: 0xEDF2F8),
                 accent: Color(hex: 0x2563EB), accent2: Color(hex: 0x7C3AED),
                 text: Color(hex: 0x0F172A), textDim: Color(hex: 0x5B6880), isDark: false),
    ]

    static func byId(_ id: String) -> AppTheme {
        all.first { $0.id == id } ?? all[0]
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = AppTheme.all[0]
}

extension EnvironmentValues {
    var theme: AppTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
