import Foundation

/// M3U / M3U8 oynatma listesi ayrıştırıcı.
/// Desteklenen: #EXTINF (tvg-id, tvg-name, tvg-logo, group-title), #EXTGRP.
enum M3UParser {
    private static let attrRegex: NSRegularExpression = {
        // anahtar="değer" çiftleri
        try! NSRegularExpression(pattern: "([A-Za-z0-9_\\-]+)=\"([^\"]*)\"", options: [])
    }()

    /// #EXTM3U satırındaki url-tvg / x-tvg-url (birden fazlaysa ilki)
    static func headerEPG(_ text: String) -> String? {
        guard let firstLine = text.split(whereSeparator: { $0.isNewline }).first.map(String.init),
              firstLine.uppercased().hasPrefix("#EXTM3U") else { return nil }
        let attrs = attributes(of: firstLine)
        guard let v = attrs["url-tvg"] ?? attrs["x-tvg-url"] ?? attrs["tvg-url"] else { return nil }
        let first = v.split(separator: ",").first.map { String($0).trimmed } ?? ""
        return first.isEmpty ? nil : first
    }

    /// Dosyadan gelen listenin metni: UTF-8, UTF-16 ya da eski Türkçe Windows kodlaması
    static func text(from data: Data) -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
           let s = String(data: data, encoding: .utf16) { return s }
        let body = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data[...]
        let utf8 = String(decoding: body, as: UTF8.self)
        var bad = 0, good = 0
        for u in utf8.unicodeScalars where u.value > 0x7F {
            if u.value == 0xFFFD { bad += 1 } else { good += 1 }
        }
        if bad > good, let s = String(data: Data(body), encoding: .windowsCP1254) { return s }
        return utf8
    }

    static func parse(_ text: String) -> [Channel] {
        var result: [Channel] = []
        result.reserveCapacity(2048)

        var name: String?
        var group: String?
        var logo: String?
        var epg: String?
        var extGroup: String?
        var index = 0

        for raw in text.split(whereSeparator: { $0.isNewline }) {
            let line = String(raw).trimmed
            if line.isEmpty { continue }

            if line.hasPrefix("#EXTINF") {
                let attrs = attributes(of: line)
                var title = displayName(of: line)
                if title.isEmpty { title = attrs["tvg-name"] ?? "" }
                name = title
                group = attrs["group-title"]
                logo = attrs["tvg-logo"]
                epg = attrs["tvg-id"]
                extGroup = nil
                continue
            }
            if line.hasPrefix("#EXTGRP:") {
                extGroup = String(line.dropFirst("#EXTGRP:".count)).trimmed
                continue
            }
            if line.hasPrefix("#") { continue }

            // Yayın adresi satırı
            let url = line
            guard url.contains("://") else {
                name = nil
                continue
            }
            let title = (name?.isEmpty == false ? name! : fallbackName(for: url))
            let g = (group?.trimmed).flatMap { $0.isEmpty ? nil : $0 } ?? extGroup ?? ""
            let ch = Channel(
                id: "m\(index)",
                key: url,
                name: title,
                group: g,
                logo: logo,
                url: url,
                epgId: epg
            )
            result.append(ch)
            index += 1
            name = nil
            group = nil
            logo = nil
            epg = nil
            extGroup = nil
        }
        return result
    }

    private static func attributes(of line: String) -> [String: String] {
        var dict: [String: String] = [:]
        let ns = line as NSString
        let matches = attrRegex.matches(in: line, options: [], range: NSRange(location: 0, length: ns.length))
        for m in matches where m.numberOfRanges >= 3 {
            let k = ns.substring(with: m.range(at: 1)).lowercased()
            let v = ns.substring(with: m.range(at: 2)).trimmed
            dict[k] = v
        }
        return dict
    }

    /// Öznitelikten sonra, tırnak dışındaki İLK virgülden sonrası kanal adıdır.
    /// Adın içindeki virgüller korunur: "Big Buck Bunny (Blender, CC BY)".
    private static func displayName(of line: String) -> String {
        var inQuote = false
        var i = line.startIndex
        while i < line.endIndex {
            let c = line[i]
            if c == "\"" {
                inQuote.toggle()
            } else if c == "," && !inQuote {
                return String(line[line.index(after: i)...]).trimmed
            }
            i = line.index(after: i)
        }
        return ""
    }

    private static func fallbackName(for url: String) -> String {
        if let u = URL(string: url) {
            let last = u.deletingPathExtension().lastPathComponent
            if !last.isEmpty && last != "/" { return last }
            return u.host ?? url
        }
        return url
    }
}

extension M3UParser {
    private static let videoExtensions: Set<String> = ["mp4", "mkv", "avi", "mov", "m4v", "wmv", "flv", "webm", "mpg", "mpeg"]

    private static let episodeRegex: NSRegularExpression = {
        // "Dizi Adı S01E02", "Dizi Adı - S1 E2", "Dizi.Adi.S01.E02"
        try! NSRegularExpression(pattern: "^(.*?)[\\s\\.\\-_|:]*S(\\d{1,2})[\\s\\.\\-_]*E(\\d{1,3})", options: [.caseInsensitive])
    }()

    /// M3U listesini canlı kanal, film ve dizi olarak ayırır.
    /// Film: adreste "/movie/" ya da video uzantısı (mp4, mkv…). Dizi: adreste "/series/".
    static func split(_ all: [Channel]) -> LibraryData {
        var lib = LibraryData()
        var seriesIndex: [String: Int] = [:]

        for ch in all {
            let lower = ch.url.lowercased()
            let path = (URL(string: ch.url)?.path ?? lower).lowercased()
            let ext = (path as NSString).pathExtension

            if lower.hasSuffix("#canli") {
                // Demo listesi: video dosyası ama canlı kanal gibi gösterilsin
                var c = ch
                c.url = String(ch.url.dropLast("#canli".count))
                lib.channels.append(c)
            } else if lower.contains("/series/") {
                let parsed = parseEpisode(ch.name)
                let key = parsed.title.searchKey
                let idx: Int
                if let i = seriesIndex[key] {
                    idx = i
                } else {
                    idx = lib.series.count
                    seriesIndex[key] = idx
                    lib.series.append(SeriesItem(id: "sm\(idx)", name: parsed.title, group: ch.group, poster: ch.logo,
                                                 seriesId: nil, rating: nil, plot: nil, year: nil, episodes: []))
                }
                var eps = lib.series[idx].episodes ?? []
                let number = parsed.episode ?? (eps.count + 1)
                eps.append(Episode(id: ch.url, season: parsed.season ?? 1, number: number,
                                   title: ch.name, url: ch.url, plot: nil, image: ch.logo, durationSecs: nil))
                lib.series[idx].episodes = eps
            } else if lower.contains("/movie/") || videoExtensions.contains(ext) {
                lib.movies.append(VodItem(id: "vm\(lib.movies.count)", key: ch.url, name: ch.name, group: ch.group,
                                          poster: ch.logo, url: ch.url, streamId: nil, rating: nil, added: nil))
            } else {
                lib.channels.append(ch)
            }
        }
        for i in lib.series.indices {
            lib.series[i].episodes?.sort { ($0.season, $0.number) < ($1.season, $1.number) }
        }
        return lib
    }

    private static func parseEpisode(_ name: String) -> (title: String, season: Int?, episode: Int?) {
        let ns = name as NSString
        guard let m = episodeRegex.firstMatch(in: name, options: [], range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 4 else {
            return (name, nil, nil)
        }
        var title = ns.substring(with: m.range(at: 1)).trimmed
        if title.isEmpty { title = name }
        return (title, Int(ns.substring(with: m.range(at: 2))), Int(ns.substring(with: m.range(at: 3))))
    }
}
