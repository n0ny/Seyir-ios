import Foundation

/// TMDB'den gelen zengin film/dizi bilgisi (Android ile aynı sunucu dosyası: tmdb.php)
struct TmdbInfo: Decodable, Equatable {
    struct Cast: Decodable, Equatable {
        let ad: String
        let rol: String?
        let foto: String?
    }

    let ok: Bool
    /// "kimlik", "arama", "sure"; eşleşme yoksa nil
    let eslesme: String?
    let tmdb: Int?
    let baslik: String?
    let ozgun: String?
    let yil: Int?
    let ozet: String?
    let puan: Double?
    /// Dakika
    let sure: Int?
    let turler: [String]?
    let yonetmen: [String]?
    let oyuncular: [Cast]?
    let arka: String?
    let afis: String?
    /// YouTube video anahtarı (yalnız resmi fragman)
    let fragman: String?

    var matched: Bool { ok && eslesme != nil && (tmdb ?? 0) > 0 }

    var title: String? { baslik.flatMap { $0.trimmed.isEmpty ? nil : $0 } }
    /// Özgün ad, gösterilen addan farklıysa
    func originalTitle(for shown: String) -> String? {
        guard let o = ozgun?.trimmed, !o.isEmpty, o.caseInsensitiveCompare(shown) != .orderedSame else { return nil }
        return o
    }
    var year: String? { yil.flatMap { $0 > 0 ? String($0) : nil } }
    var genres: String? { turler.flatMap { $0.isEmpty ? nil : $0.prefix(3).joined(separator: ", ") } }

    var trailerURL: URL? {
        guard let f = fragman, !f.isEmpty else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(f)")
    }
}

/// Kural: emin değilsek hiçbir şey göstermeyiz. Eşleştirmeyi sunucu yapar; burada yalnız ad temizlenir ve sorulur.
@MainActor
enum Tmdb {
    private static var cache: [String: TmdbInfo?] = [:]
    private static let wrongKey = "tmdb_wrong"

    /// Ayar açık mı ve kullanıcı bu içerik için "Bu bilgi yanlış" dememiş mi
    static func allowed(_ key: String) -> Bool {
        AppSettings.flag("rich_info", default: true) && !(UserDefaults.standard.stringArray(forKey: wrongKey) ?? []).contains(key)
    }

    static func markWrong(_ key: String) {
        var l = UserDefaults.standard.stringArray(forKey: wrongKey) ?? []
        if !l.contains(key) { l.append(key) }
        UserDefaults.standard.set(l, forKey: wrongKey)
    }

    private static var address: (base: String, key: String) {
#if DEBUG
        if let u = UserDefaults.standard.string(forKey: "uiTmdb") { return (u, "deneme") }
#endif
        return ("https://barisguresci.com.tr/seyir/tmdb.php", Telemetry.appKeyValue)
    }

    /// Hata olursa ya da eşleşme yoksa nil; sayfa sağlayıcının bilgisiyle kalır
    static func lookup(tv: Bool, id: Int?, name: String, year: String?, durationSecs: Double?) async -> TmdbInfo? {
        let (base, key) = address
        guard !key.isEmpty, var comps = URLComponents(string: base) else { return nil }
        let (title, nameYear) = cleanTitle(name)
        let y = LibraryOrder.yearOf(year) ?? nameYear
        // Süre yalnız filmde ve makul aralıktaysa kullanılır
        let minutes = tv ? 0 : Int((durationSecs ?? 0) / 60)
        let mins = (30...400).contains(minutes) ? minutes : 0
        let tmdbId = id ?? 0
        if tmdbId <= 0 && (title.isEmpty || (y == nil && mins == 0)) { return nil }
        let lang = Lang.current == "en" ? "en" : "tr"
        let cacheKey = "\(tv)|\(tmdbId)|\(title)|\(y ?? 0)|\(mins)|\(lang)"
        if let c = cache[cacheKey] { return c }
        var items = [URLQueryItem(name: "k", value: key), URLQueryItem(name: "tur", value: tv ? "tv" : "movie")]
        if tmdbId > 0 { items.append(URLQueryItem(name: "id", value: String(tmdbId))) }
        items.append(URLQueryItem(name: "ad", value: title))
        if let y { items.append(URLQueryItem(name: "yil", value: String(y))) } else if mins > 0 { items.append(URLQueryItem(name: "dk", value: String(mins))) }
        items.append(URLQueryItem(name: "dil", value: lang))
        comps.queryItems = items
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = comps.url, let data = try? await Net.data(url), let info = try? JSONDecoder().decode(TmdbInfo.self, from: data) else { return nil }
        let result = info.matched ? info : nil
        // Sunucu "anahtar yok" gibi bir hata verdiyse önbelleğe yazma; sonra düzelebilir
        if info.ok { cache[cacheKey] = .some(result) }
        return result
    }

    // Kalite, dil ve ülke etiketleri: adın başında/sonunda sık görülür
    nonisolated private static let noise = "(?<![\\p{L}\\p{N}])(4k|uhd|fhd|hd|sd|hdr|hevc|h\\.?26[45]|x26[45]|1080p|720p|2160p|480p|webrip|web-?dl|bluray|brrip|dvdrip|dual|multi|dublaj|dublajli|dublajlı|altyazi|altyazili|altyazılı|eng|türkçe|turkce|vizyon|yerli|yabanci|yabancı)(?![\\p{L}\\p{N}])"

    /// "TR | Esaretin Bedeli (1994) 4K" → ("Esaretin Bedeli", 1994)
    nonisolated static func cleanTitle(_ raw: String) -> (String, Int?) {
        var s = raw.trimmed
        func drop(_ pattern: String, _ with: String = " ", ignoreCase: Bool = false) {
            s = s.replacingOccurrences(of: pattern, with: with, options: ignoreCase ? [.regularExpression, .caseInsensitive] : .regularExpression)
        }
        // Baştaki "TR |", "TR:", "[TR]", "|TR|" gibi önekler
        drop("^\\s*[\\[(|]?\\s*[A-Z]{2,3}\\s*[\\])|:]\\s*", "")
        var year: Int?
        for p in ["[(\\[]((19|20)\\d{2})[)\\]]", "(^|\\s|-)((19|20)\\d{2})\\s*$"] where year == nil {
            if let r = s.range(of: p, options: .regularExpression) {
                year = LibraryOrder.yearOf(String(s[r]))
                s.removeSubrange(r)
            }
        }
        drop("[\\[(][^\\])]{0,30}[\\])]")
        drop(noise, ignoreCase: true)
        drop("[|_]+")
        drop("\\s+")
        return (s.trimmingCharacters(in: CharacterSet(charactersIn: " -–:.")), year)
    }
}
