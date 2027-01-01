import Foundation

/// Film ve dizilerin sıralanması.
enum LibrarySort: String, CaseIterable, Identifiable {
    case list, newest, oldest, rating, year, name

    var id: String { rawValue }

    var label: String {
        switch self {
        case .list: return loc("Listedeki sıra", "Playlist order")
        case .newest: return loc("Son eklenen", "Recently added first")
        case .oldest: return loc("İlk eklenen", "Oldest first")
        case .rating: return loc("Puan", "Rating")
        case .year: return loc("Yıl", "Year")
        case .name: return "A – Z"
        }
    }

    /// Menüdeki adı (puan ve yılda yönü de yazar)
    var menuLabel: String {
        switch self {
        case .rating: return label + " · " + loc("yüksekten düşüğe", "high to low")
        case .year: return label + " · " + loc("yeniden eskiye", "new to old")
        default: return label
        }
    }
}

/// Tarihi, puanı ya da yılı bilinmeyenler sona gelir; eşitlerde liste sırası korunur.
enum LibraryOrder {
    static func movies(_ l: [VodItem], _ s: LibrarySort, language: String) -> [VodItem] {
        order(l, s, language: language, added: { $0.added }, rating: { $0.rating }, year: { $0.year }, name: { $0.name })
    }

    static func series(_ l: [SeriesItem], _ s: LibrarySort, language: String) -> [SeriesItem] {
        order(l, s, language: language, added: { $0.added }, rating: { $0.rating }, year: { $0.year }, name: { $0.name })
    }

    /// Bilgisi hiç olmayan sıralama gösterilmez (M3U listelerinde tarih, puan ve yıl yok).
    static func options(added: Bool, rating: Bool, year: Bool) -> [LibrarySort] {
        LibrarySort.allCases.filter {
            switch $0 {
            case .newest, .oldest: return added
            case .rating: return rating
            case .year: return year
            default: return true
            }
        }
    }

    /// "2019", "2019-05-01", "01.05.2019" → 2019; bilinmiyorsa nil
    static func yearOf(_ text: String?) -> Int? {
        guard let text, text.utf8.count >= 4 else { return nil }
        let c = Array(text.utf8)
        for i in 0...(c.count - 4) {
            let century = c[i] == 49 ? c[i + 1] == 57 : (c[i] == 50 && c[i + 1] == 48)
            guard century, (48...57).contains(c[i + 2]), (48...57).contains(c[i + 3]) else { continue }
            return (c[i] == 49 ? 1900 : 2000) + Int(c[i + 2] - 48) * 10 + Int(c[i + 3] - 48)
        }
        return nil
    }

    private static func order<T>(_ l: [T], _ s: LibrarySort, language: String, added: (T) -> Double?, rating: (T) -> Double?,
                                 year: (T) -> String?, name: (T) -> String) -> [T] {
        switch s {
        case .list: return l
        case .newest: return sorted(l, by: { max(added($0) ?? 0, 0) }) { $0 > $1 }
        case .oldest: return sorted(l, by: { (x: T) -> Double in let a = added(x) ?? 0; return a > 0 ? a : .infinity }) { $0 < $1 }
        case .rating: return sorted(l, by: { max(rating($0) ?? 0, 0) }) { $0 > $1 }
        case .year: return sorted(l, by: { yearOf(year($0)) ?? 0 }) { $0 > $1 }
        case .name:
            // Türkçe'de ç c'den, ş s'den sonra gelsin: harf sırası uygulamanın diline göre
            let locale = Locale(identifier: language == "en" ? "en_US" : "tr_TR")
            return sorted(l, by: { String(name($0).drop { !$0.isLetter && !$0.isNumber }) }) {
                $0.compare($1, options: [.caseInsensitive], range: nil, locale: locale) == .orderedAscending
            }
        }
    }

    private static func sorted<T, K: Equatable>(_ l: [T], by key: (T) -> K, _ before: (K, K) -> Bool) -> [T] {
        let keys = l.map(key)
        return l.indices.sorted { a, b in
            if before(keys[a], keys[b]) { return true }
            if before(keys[b], keys[a]) { return false }
            return a < b
        }.map { l[$0] }
    }
}
