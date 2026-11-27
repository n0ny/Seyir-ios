import Foundation

/// Bir program (saatler UTC saniye).
struct EPGProgram: Codable, Hashable, Identifiable {
    var start: Double
    var end: Double
    var title: String
    var desc: String?

    var id: String { "\(Int(start))-\(title)" }
}

/// Yayın akışı önbelleği (liste başına).
private struct EPGCache: Codable {
    var updated: Double
    var url: String
    var byKey: [String: [EPGProgram]]
}

/// Yayın akışı: XMLTV (Xtream xmltv.php ya da M3U url-tvg) indirilir, kanallarla eşleştirilir.
/// Xtream'de bir kanalın akışı yoksa get_short_epg ile o kanal için ayrıca istenir.
@MainActor
final class EPGStore: ObservableObject {
    @Published private(set) var byKey: [String: [EPGProgram]] = [:]
    @Published private(set) var loading = false
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var errorText: String?
    @Published private(set) var sourceURL: String?
    /// Dakikada bir artar; "şimdi" satırları tazelensin diye
    @Published private(set) var minuteTick = 0

    private var loadedFor: String?
    private var task: Task<Void, Never>?
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.minuteTick += 1 }
        }
    }

    static var enabled: Bool { (UserDefaults.standard.object(forKey: "epg_enabled") as? Bool) ?? true }
    static var shiftHours: Int { UserDefaults.standard.integer(forKey: "epg_shift") }
    private var shift: Double { Double(EPGStore.shiftHours) * 3600 }

    var hasData: Bool { !byKey.isEmpty }
    var channelCount: Int { byKey.count }
    var programCount: Int { byKey.values.reduce(0) { $0 + $1.count } }

    // MARK: - Sorgular

    func schedule(for ch: Channel) -> [EPGProgram] {
        guard let list = byKey[ch.key] else { return [] }
        if shift == 0 { return list }
        return list.map { EPGProgram(start: $0.start + shift, end: $0.end + shift, title: $0.title, desc: $0.desc) }
    }

    /// Şimdi oynayan program
    func current(for ch: Channel) -> EPGProgram? {
        guard let list = byKey[ch.key], !list.isEmpty else { return nil }
        let now = Date().timeIntervalSince1970 - shift
        guard let i = list.lastIndex(where: { $0.start <= now }), list[i].end > now else { return nil }
        let p = list[i]
        return EPGProgram(start: p.start + shift, end: p.end + shift, title: p.title, desc: p.desc)
    }

    /// Sıradaki program
    func next(for ch: Channel) -> EPGProgram? {
        guard let list = byKey[ch.key], !list.isEmpty else { return nil }
        let now = Date().timeIntervalSince1970 - shift
        guard let p = list.first(where: { $0.start > now }) else { return nil }
        return EPGProgram(start: p.start + shift, end: p.end + shift, title: p.title, desc: p.desc)
    }

    func hasSchedule(_ ch: Channel) -> Bool { byKey[ch.key]?.isEmpty == false }

    // MARK: - Yükleme

    /// Liste değişince ya da açılışta çağrılır. 6 saatten taze önbellek varsa indirmez.
    func ensure(playlist: Playlist?, url: String?, channels: [Channel], force: Bool = false) {
        guard EPGStore.enabled, let p = playlist else {
            task?.cancel()
            byKey = [:]
            loadedFor = nil
            loading = false
            return
        }
        guard let url, let u = URL(string: url) else {
            task?.cancel()
            byKey = [:]
            loadedFor = p.id
            sourceURL = nil
            loading = false
            errorText = nil
            return
        }
        sourceURL = url
        if !force, loadedFor == p.id, !byKey.isEmpty || loading { return }

        if !force, let cache = Disk.loadCache(EPGCache.self, from: cacheName(p)), cache.url == url {
            byKey = cache.byKey
            lastUpdated = Date(timeIntervalSince1970: cache.updated)
            loadedFor = p.id
            if Date().timeIntervalSince1970 - cache.updated < 6 * 3600 { return }
        }

        task?.cancel()
        loading = true
        errorText = nil
        loadedFor = p.id
        let wanted = channels.map { EPGLoader.Wanted(key: $0.key, epgId: $0.epgId, nameKey: $0.sk) }
        task = Task { [weak self] in
            do {
                let result = try await EPGLoader.load(url: u, channels: wanted)
                guard !Task.isCancelled, let self, self.loadedFor == p.id else { return }
                self.byKey = result
                self.lastUpdated = Date()
                self.loading = false
                self.errorText = result.isEmpty ? loc("Yayın akışında bu listenin kanallarıyla eşleşen program bulunamadı.",
                                                     "No programs in the guide matched this list's channels.") : nil
                Disk.saveCache(EPGCache(updated: Date().timeIntervalSince1970, url: url, byKey: result), to: self.cacheName(p))
            } catch {
                guard !Task.isCancelled, let self, self.loadedFor == p.id else { return }
                self.loading = false
                self.errorText = error.localizedDescription
            }
        }
    }

    /// Xtream: kanalın akışı yoksa yalnız o kanal için sunucudan iste.
    func loadShort(for ch: Channel, playlist: Playlist?) async {
        guard EPGStore.enabled, byKey[ch.key]?.isEmpty != false,
              let p = playlist, p.kind == .xtream, ch.key.hasPrefix("x") else { return }
        let sid = String(ch.key.dropFirst())
        if let list = try? await XtreamAPI(p).shortEPG(streamId: sid), !list.isEmpty {
            byKey[ch.key] = list
        }
    }

    func clearCache(for p: Playlist) {
        Disk.removeCache(cacheName(p))
        byKey = [:]
        loadedFor = nil
        lastUpdated = nil
    }

    /// Zaman kaydırma değişince ekranlar tazelensin
    func touch() { minuteTick += 1 }

    private func cacheName(_ p: Playlist) -> String { "epg-\(p.id).json" }
}

// MARK: - İndirme ve ayrıştırma

enum EPGLoader {
    struct Wanted {
        let key: String
        let epgId: String?
        let nameKey: String
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 600
        return URLSession(configuration: c)
    }()

    static func load(url: URL, channels: [Wanted]) async throws -> [String: [EPGProgram]] {
        let (tmp, resp) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: tmp) }
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            throw AppError.http(h.statusCode)
        }
        // Sıkıştırılmış (.gz) dosya desteklenmiyor
        if let fh = try? FileHandle(forReadingFrom: tmp) {
            let head = fh.readData(ofLength: 2)
            try? fh.close()
            if head.count == 2 && head[head.startIndex] == 0x1f && head[head.startIndex + 1] == 0x8b {
                throw EPGError.compressed
            }
        }
        guard let stream = InputStream(url: tmp) else { throw AppError.format }

        var idMap: [String: [String]] = [:]
        var nameMap: [String: [String]] = [:]
        for c in channels {
            if let id = c.epgId?.trimmed.lowercased(), !id.isEmpty {
                idMap[id, default: []].append(c.key)
            }
            nameMap[c.nameKey, default: []].append(c.key)
        }
        let now = Date().timeIntervalSince1970
        let parser = XMLTVParser(idMap: idMap, nameMap: nameMap,
                                 windowStart: now - 6 * 3600, windowEnd: now + 48 * 3600)
        let xml = XMLParser(stream: stream)
        xml.delegate = parser
        xml.shouldResolveExternalEntities = false
        _ = xml.parse()
        if parser.programmeCount == 0 && parser.channelCount == 0 {
            throw AppError.format
        }
        var result = parser.result
        for (k, v) in result {
            var seen = Set<Double>()
            result[k] = v.sorted { $0.start < $1.start }.filter { seen.insert($0.start).inserted }
        }
        return result
    }
}

enum EPGError: LocalizedError {
    case compressed
    var errorDescription: String? {
        loc("Yayın akışı dosyası sıkıştırılmış (.gz); bu biçim henüz desteklenmiyor.",
            "The guide file is compressed (.gz); this format is not supported yet.")
    }
}

/// XMLTV akışlı ayrıştırıcı (dosyanın tamamını belleğe almaz).
final class XMLTVParser: NSObject, XMLParserDelegate {
    private let idMap: [String: [String]]
    private let nameMap: [String: [String]]
    private let windowStart: Double
    private let windowEnd: Double

    /// XMLTV kanal kimliği → bizim kanal anahtarlarımız (görünen ad ile bulunanlar)
    private var byName: [String: [String]] = [:]
    private var resolved: [String: [String]] = [:]

    private(set) var result: [String: [EPGProgram]] = [:]
    private(set) var programmeCount = 0
    private(set) var channelCount = 0

    private var channelId: String?
    private var capturing = false
    private var text = ""
    private var progKeys: [String] = []
    private var progStart: Double = 0
    private var progEnd: Double = 0
    private var progTitle = ""
    private var progDesc = ""
    private var inProgramme = false

    init(idMap: [String: [String]], nameMap: [String: [String]], windowStart: Double, windowEnd: Double) {
        self.idMap = idMap
        self.nameMap = nameMap
        self.windowStart = windowStart
        self.windowEnd = windowEnd
    }

    private func keys(for id: String) -> [String] {
        if let r = resolved[id] { return r }
        var out = idMap[id.lowercased()] ?? []
        for k in byName[id] ?? [] where !out.contains(k) { out.append(k) }
        resolved[id] = out
        return out
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "channel":
            channelId = attributeDict["id"]
            channelCount += 1
        case "display-name":
            if channelId != nil {
                capturing = true
                text = ""
            }
        case "programme":
            programmeCount += 1
            inProgramme = false
            guard let id = attributeDict["channel"] else { return }
            let ks = keys(for: id)
            guard !ks.isEmpty,
                  let s = XMLTVParser.time(attributeDict["start"]),
                  let e = XMLTVParser.time(attributeDict["stop"]) ?? Optional(s + 3600),
                  e > windowStart, s < windowEnd else { return }
            inProgramme = true
            progKeys = ks
            progStart = s
            progEnd = e
            progTitle = ""
            progDesc = ""
        case "title", "desc":
            if inProgramme {
                capturing = true
                text = ""
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if capturing { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "display-name":
            if capturing, let id = channelId {
                let nk = text.trimmed.searchKey
                if let ks = nameMap[nk] {
                    for k in ks where !(byName[id]?.contains(k) ?? false) { byName[id, default: []].append(k) }
                    resolved[id] = nil
                }
            }
            capturing = false
        case "channel":
            channelId = nil
        case "title":
            if inProgramme && progTitle.isEmpty { progTitle = text.trimmed }
            capturing = false
        case "desc":
            if inProgramme && progDesc.isEmpty { progDesc = String(text.trimmed.prefix(400)) }
            capturing = false
        case "programme":
            if inProgramme {
                let p = EPGProgram(start: progStart, end: progEnd,
                                   title: progTitle.isEmpty ? "—" : progTitle,
                                   desc: progDesc.isEmpty ? nil : progDesc)
                for k in progKeys { result[k, default: []].append(p) }
            }
            inProgramme = false
        default:
            break
        }
    }

    /// "20261128020000 +0300" → UTC saniye
    static func time(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let b = Array(raw.utf8)
        guard b.count >= 12 else { return nil }
        func num(_ from: Int, _ len: Int) -> Int? {
            var v = 0
            for i in from..<(from + len) {
                guard i < b.count, b[i] >= 48, b[i] <= 57 else { return nil }
                v = v * 10 + Int(b[i] - 48)
            }
            return v
        }
        guard let y = num(0, 4), let mo = num(4, 2), let d = num(6, 2), let h = num(8, 2), let mi = num(10, 2) else { return nil }
        let sec = (b.count >= 14 ? num(12, 2) : 0) ?? 0
        var offset = 0
        if let idx = b.firstIndex(where: { $0 == 43 || $0 == 45 }), idx >= 12, idx + 4 < b.count + 0,
           let oh = num(idx + 1, 2), let om = num(idx + 3, 2) {
            offset = (oh * 3600 + om * 60) * (b[idx] == 45 ? -1 : 1)
        }
        let days = daysFromCivil(y, mo, d)
        return Double(days * 86400 + h * 3600 + mi * 60 + sec - offset)
    }

    private static func daysFromCivil(_ y0: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y0 - 1 : y0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }
}
