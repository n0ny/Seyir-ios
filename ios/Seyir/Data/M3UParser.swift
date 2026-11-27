import Foundation

/// M3U / M3U8 oynatma listesi ayrıştırıcı.
/// Desteklenen: #EXTINF (tvg-id, tvg-name, tvg-logo, group-title), #EXTGRP.
enum M3UParser {
    private static let attrRegex: NSRegularExpression = {
        // anahtar="değer" çiftleri
        try! NSRegularExpression(pattern: "([A-Za-z0-9_\\-]+)=\"([^\"]*)\"", options: [])
    }()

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

    /// Tırnak dışındaki son virgülden sonrası kanal adıdır.
    private static func displayName(of line: String) -> String {
        var inQuote = false
        var lastComma: String.Index?
        var i = line.startIndex
        while i < line.endIndex {
            let c = line[i]
            if c == "\"" {
                inQuote.toggle()
            } else if c == "," && !inQuote {
                lastComma = i
            }
            i = line.index(after: i)
        }
        guard let comma = lastComma else { return "" }
        return String(line[line.index(after: comma)...]).trimmed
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
