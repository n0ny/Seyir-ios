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

/// Android'deki Theme.kt ile aynı 6 tema (adlar ve renkler).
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
    /// Vurgu renginin üstündeki yazı ve simge
    let onAccent: Color
    let border: Color
    let text: Color
    let textDim: Color
    let isDark: Bool

    var name: String { loc(tr, en) }

    /// Yıldızlar: açık temada sarı okunmuyor, koyu sarı olur
    var star: Color { isDark ? .yellow : Color(hex: 0xD98A00) }

    var background: LinearGradient {
        LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
    }

    var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func == (a: AppTheme, b: AppTheme) -> Bool { a.id == b.id }

    static let all: [AppTheme] = [
        AppTheme(id: "gece", tr: "Gece", en: "Night",
                 bgTop: Color(hex: 0x0A0C10), bgBottom: Color(hex: 0x0F1218),
                 surface: Color(hex: 0x151922), surface2: Color(hex: 0x1C212C),
                 accent: Color(hex: 0xFFB547), accent2: Color(hex: 0xFFB547), onAccent: Color(hex: 0x16110A), border: Color(hex: 0x252B38),
                 text: Color(hex: 0xF2F4F8), textDim: Color(hex: 0x9AA3B5), isDark: true),
        AppTheme(id: "kis", tr: "Kış", en: "Winter",
                 bgTop: Color(hex: 0x0B1424), bgBottom: Color(hex: 0x0E192C),
                 surface: Color(hex: 0x13203A), surface2: Color(hex: 0x1A2B4A),
                 accent: Color(hex: 0xA8DEFF), accent2: Color(hex: 0xA8DEFF), onAccent: Color(hex: 0x06223A), border: Color(hex: 0x24375A),
                 text: Color(hex: 0xEEF5FF), textDim: Color(hex: 0xA3B8D6), isDark: true),
        AppTheme(id: "okyanus", tr: "Okyanus", en: "Ocean",
                 bgTop: Color(hex: 0x06141B), bgBottom: Color(hex: 0x091A23),
                 surface: Color(hex: 0x0D2230), surface2: Color(hex: 0x123044),
                 accent: Color(hex: 0x3FD0C9), accent2: Color(hex: 0x3FD0C9), onAccent: Color(hex: 0x042A28), border: Color(hex: 0x1B3D52),
                 text: Color(hex: 0xEAF6FA), textDim: Color(hex: 0x8FB3C2), isDark: true),
        AppTheme(id: "ametist", tr: "Ametist", en: "Amethyst",
                 bgTop: Color(hex: 0x0E0B16), bgBottom: Color(hex: 0x130F1E),
                 surface: Color(hex: 0x1A1526), surface2: Color(hex: 0x241D35),
                 accent: Color(hex: 0xB69CFF), accent2: Color(hex: 0xB69CFF), onAccent: Color(hex: 0x1E1238), border: Color(hex: 0x2F2645),
                 text: Color(hex: 0xF3F0FA), textDim: Color(hex: 0xA69BC0), isDark: true),
        AppTheme(id: "zumrut", tr: "Zümrüt", en: "Emerald",
                 bgTop: Color(hex: 0x08110D), bgBottom: Color(hex: 0x0B1611),
                 surface: Color(hex: 0x11201A), surface2: Color(hex: 0x172C23),
                 accent: Color(hex: 0x4ADE80), accent2: Color(hex: 0x4ADE80), onAccent: Color(hex: 0x06240F), border: Color(hex: 0x21392E),
                 text: Color(hex: 0xEEF7F2), textDim: Color(hex: 0x93B3A3), isDark: true),
        AppTheme(id: "gunisigi", tr: "Gün ışığı", en: "Daylight",
                 bgTop: Color(hex: 0xF5F3EF), bgBottom: Color(hex: 0xECE8E1),
                 surface: Color(hex: 0xFFFFFF), surface2: Color(hex: 0xECE8E1),
                 accent: Color(hex: 0xD9480F), accent2: Color(hex: 0xD9480F), onAccent: Color(hex: 0xFFFFFF), border: Color(hex: 0xDDD7CC),
                 text: Color(hex: 0x1A1A1A), textDim: Color(hex: 0x5E5A52), isDark: false),
    ]

    /// Yeni kurulumda Gün ışığı
    static let defaultId = "gunisigi"

    /// Eski sürümlerdeki temaların karşılığı
    private static let renamed = ["sahil": "okyanus", "gunbatimi": "ametist", "kar": "gunisigi"]

    static func byId(_ id: String) -> AppTheme {
        all.first { $0.id == (renamed[id] ?? id) } ?? all[0]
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
