import SwiftUI

enum SubSize: String, CaseIterable, Identifiable {
    case small, medium, large, xlarge
    var id: String { rawValue }
    var scale: Float {
        switch self {
        case .small: return 0.75
        case .medium: return 1
        case .large: return 1.35
        case .xlarge: return 1.75
        }
    }
    var label: String {
        switch self {
        case .small: return loc("Küçük", "Small")
        case .medium: return loc("Orta", "Medium")
        case .large: return loc("Büyük", "Large")
        case .xlarge: return loc("Çok büyük", "Very large")
        }
    }
}

enum SubColor: String, CaseIterable, Identifiable {
    case white, yellow, green, blue
    var id: String { rawValue }
    var rgb: UInt32 {
        switch self {
        case .white: return 0xFFFFFF
        case .yellow: return 0xFFE14D
        case .green: return 0x7DF58A
        case .blue: return 0x7FD4FF
        }
    }
    /// Ekran okuyucu için; ekranda yalnız renk görünür
    var label: String {
        switch self {
        case .white: return loc("Beyaz", "White")
        case .yellow: return loc("Sarı", "Yellow")
        case .green: return loc("Yeşil", "Green")
        case .blue: return loc("Mavi", "Blue")
        }
    }
}

enum SubBackground: String, CaseIterable, Identifiable {
    case none, shade, black
    var id: String { rawValue }
    /// 0–255
    var opacity: Int {
        switch self {
        case .none: return 0
        case .shade: return 140
        case .black: return 255
        }
    }
    var label: String {
        switch self {
        case .none: return loc("Yok", "None")
        case .shade: return loc("Yarı saydam", "Translucent")
        case .black: return loc("Siyah", "Black")
        }
    }
}

/// Altyazının görünümü. Kullanıcı hiç dokunmadıysa kaydı yoktur ve oynatıcının kendi görünümü kalır.
struct SubtitleLook: Equatable {
    var size: SubSize = .medium
    var color: SubColor = .white
    var background: SubBackground = .none

    static let sizeKey = "sub_size", colorKey = "sub_color", backgroundKey = "sub_background"

    static var saved: SubtitleLook? {
        let d = UserDefaults.standard
        let s = d.string(forKey: sizeKey), c = d.string(forKey: colorKey), b = d.string(forKey: backgroundKey)
        if s == nil && c == nil && b == nil { return nil }
        return SubtitleLook(size: SubSize(rawValue: s ?? "") ?? .medium,
                            color: SubColor(rawValue: c ?? "") ?? .white,
                            background: SubBackground(rawValue: b ?? "") ?? .none)
    }

    static func save(_ look: SubtitleLook?) {
        let d = UserDefaults.standard
        d.set(look?.size.rawValue, forKey: sizeKey)
        d.set(look?.color.rawValue, forKey: colorKey)
        d.set(look?.background.rawValue, forKey: backgroundKey)
    }

    /// Renk ve arka plan VLC'ye yalnız oynatıcı kurulurken verilebiliyor (boyut anında değişir)
    var vlcOptions: [String] {
        var o: [String] = []
        if color != .white { o.append("--freetype-color=\(color.rgb)") }
        if background != .none {
            o.append("--freetype-background-color=0")
            o.append("--freetype-background-opacity=\(background.opacity)")
        }
        return o
    }
}
