import Foundation

/// Uygulamanın o anki dili ("tr" ya da "en"). AppSettings değiştirir.
enum Lang {
    static var current: String = Lang.device

    /// Cihaz dili Türkçe ise "tr", değilse "en".
    static var device: String {
        let first = Locale.preferredLanguages.first?.lowercased() ?? "tr"
        return first.hasPrefix("tr") ? "tr" : "en"
    }
}

/// Android'deki loc("Türkçe", "English") ile aynı kullanım.
func loc(_ tr: String, _ en: String) -> String {
    Lang.current == "en" ? en : tr
}

extension String {
    /// Türkçe karakter ve büyük/küçük harf duyarsız arama anahtarı.
    /// "İSTANBUL", "istanbul", "Istanbul" ve "ıstanbul" aynı sonucu verir.
    var searchKey: String {
        let lower = self.lowercased(with: Locale(identifier: "tr_TR"))
        var out = String()
        out.reserveCapacity(lower.count)
        for ch in lower {
            switch ch {
            case "ı", "î": out.append("i")
            case "ş": out.append("s")
            case "ğ": out.append("g")
            case "ü", "û": out.append("u")
            case "ö": out.append("o")
            case "ç": out.append("c")
            case "â": out.append("a")
            default: out.append(ch)
            }
        }
        return out.folding(options: [.diacriticInsensitive], locale: nil)
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
