import Foundation

enum Net {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 120
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    static func data(_ url: URL) async throws -> Data {
        let (data, resp) = try await session.data(from: url)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            throw AppError.http(h.statusCode)
        }
        return data
    }
}

enum AppError: LocalizedError {
    case badAddress
    case auth
    case expired
    case http(Int)
    case format
    case empty
    case notList
    case fileMissing

    var errorDescription: String? {
        switch self {
        case .badAddress: return loc("Adres geçersiz. Örnek: http://alanadi.com:8080", "Invalid address. Example: http://domain.com:8080")
        case .auth: return loc("Kullanıcı adı ya da şifre hatalı.", "Wrong username or password.")
        case .expired: return loc("Aboneliğin sona ermiş ya da hesap etkin değil.", "Your subscription has expired or the account is not active.")
        case .http(let code): return loc("Sunucu yanıt vermedi (hata \(code)).", "The server did not respond (error \(code)).")
        case .format: return loc("Sunucudan beklenmeyen yanıt geldi.", "Unexpected response from the server.")
        case .notList: return loc("Bu dosya bir IPTV listesi değil ya da içinde hiç kanal yok.", "This file isn't an IPTV list, or it has no channels in it.")
        case .fileMissing: return loc("Bu listenin dosyası bu cihazda yok. Ayarlar'da listeye basılı tutup dosyayı yeniden seç.",
                                      "This list's file isn't on this device. Long-press the list in Settings and choose the file again.")
        case .empty: return loc("Listede oynatılabilir kanal bulunamadı.", "No playable channels found in the list.")
        }
    }
}

/// JSON'daki sayı ya da metin alanlarını metne çevirir (Xtream panelleri ikisini de gönderir).
func jstr(_ any: Any?) -> String? {
    switch any {
    case let s as String: return s
    case let n as NSNumber: return n.stringValue
    default: return nil
    }
}

struct XtreamAPI {
    let server: String
    let username: String
    let password: String

    init(server: String, username: String, password: String) {
        self.server = XtreamAPI.normalize(server)
        self.username = username.trimmed
        self.password = password.trimmed
    }

    init(_ p: Playlist) {
        self.init(server: p.server, username: p.username, password: p.password)
    }

    /// "alanadi.com:8080/" → "http://alanadi.com:8080". player_api.php ve get.php kısmını atar.
    static func normalize(_ raw: String) -> String {
        var s = raw.trimmed
        if s.isEmpty { return s }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "http://" + s
        }
        if let q = s.firstIndex(of: "?") { s = String(s[..<q]) }
        for tail in ["/player_api.php", "/get.php", "/xmltv.php"] where s.lowercased().hasSuffix(tail) {
            s = String(s.dropLast(tail.count))
        }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    /// Kullanıcı get.php?username=..&password=.. bağlantısı yapıştırırsa bilgileri ayıklar.
    static func parseFullLink(_ raw: String) -> (server: String, user: String, pass: String)? {
        guard let comps = URLComponents(string: raw.trimmed),
              let items = comps.queryItems,
              let u = items.first(where: { $0.name == "username" })?.value,
              let p = items.first(where: { $0.name == "password" })?.value,
              !u.isEmpty, !p.isEmpty else { return nil }
        return (normalize(raw), u, p)
    }

    private func apiURL(_ action: String?, extra: [URLQueryItem] = []) -> URL? {
        guard var comps = URLComponents(string: server + "/player_api.php") else { return nil }
        var items = [URLQueryItem(name: "username", value: username),
                     URLQueryItem(name: "password", value: password)]
        if let action { items.append(URLQueryItem(name: "action", value: action)) }
        items.append(contentsOf: extra)
        comps.queryItems = items
        // "+" işaretini de kodla (bazı sunucular boşluk sanıyor)
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return comps.url
    }

    private func json(_ action: String?) async throws -> Any {
        guard let url = apiURL(action) else { throw AppError.badAddress }
        let data = try await Net.data(url)
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw AppError.format
        }
        return obj
    }

    /// Giriş kontrolü + hesap bilgisi.
    func login() async throws -> AccountInfo {
        guard URL(string: server) != nil, !server.isEmpty else { throw AppError.badAddress }
        let obj = try await json(nil)
        guard let root = obj as? [String: Any],
              let info = root["user_info"] as? [String: Any] else {
            throw AppError.format
        }
        if jstr(info["auth"]) != "1" { throw AppError.auth }
        let status = jstr(info["status"])
        if let st = status?.lowercased(), st != "active" { throw AppError.expired }
        var expiry: Date?
        if let e = jstr(info["exp_date"]), let t = Double(e), t > 0 {
            expiry = Date(timeIntervalSince1970: t)
        }
        let tz = (root["server_info"] as? [String: Any]).flatMap { jstr($0["timezone"]) }
        return AccountInfo(status: status, expiry: expiry, timezone: tz)
    }

    /// Canlı kanallar, kategorilerin sunucudaki sırasıyla.
    func liveChannels() async throws -> [Channel] {
        async let catsObj = json("get_live_categories")
        async let streamsObj = json("get_live_streams")

        // Kategoriler gelmezse kanallar yine de "Diğer" altında gösterilir.
        let catsAny: Any? = try? await catsObj
        let cats = (catsAny as? [[String: Any]]) ?? []
        let streamsAny: Any = try await streamsObj
        guard let streams = streamsAny as? [[String: Any]] else { throw AppError.format }

        var order: [String] = []
        var names: [String: String] = [:]
        for c in cats {
            guard let id = jstr(c["category_id"]) else { continue }
            order.append(id)
            names[id] = jstr(c["category_name"])?.trimmed ?? ""
        }

        var buckets: [String: [Channel]] = [:]
        var leftovers: [Channel] = []
        for s in streams {
            guard let sid = jstr(s["stream_id"]) else { continue }
            let name = jstr(s["name"])?.trimmed ?? sid
            let catId = jstr(s["category_id"]) ?? ""
            let ext = streamExtension(jstr(s["container_extension"]))
            let ch = Channel(
                id: "x\(sid)",
                key: "x\(sid)",
                name: name,
                group: names[catId] ?? "",
                logo: jstr(s["stream_icon"]),
                url: streamURL(id: sid, ext: ext),
                epgId: jstr(s["epg_channel_id"]),
                archiveDays: jstr(s["tv_archive"]) == "1" ? max(Int(jstr(s["tv_archive_duration"]) ?? "") ?? 1, 1) : nil
            )
            if names[catId] != nil {
                buckets[catId, default: []].append(ch)
            } else {
                leftovers.append(ch)
            }
        }
        var result: [Channel] = []
        result.reserveCapacity(streams.count)
        for id in order { result.append(contentsOf: buckets[id] ?? []) }
        result.append(contentsOf: leftovers)
        return result
    }

    // MARK: - Filmler ve diziler

    private func categories(_ action: String) async -> (order: [String], names: [String: String]) {
        let any: Any? = try? await json(action)
        var order: [String] = []
        var names: [String: String] = [:]
        for c in (any as? [[String: Any]]) ?? [] {
            guard let id = jstr(c["category_id"]) else { continue }
            order.append(id)
            names[id] = jstr(c["category_name"])?.trimmed ?? ""
        }
        return (order, names)
    }

    /// Kategori sırasına göre dizer; kategorisi bilinmeyenler sona.
    private func ordered<T>(_ items: [(cat: String, item: T)], order: [String], names: [String: String]) -> [T] {
        var buckets: [String: [T]] = [:]
        var rest: [T] = []
        for (cat, item) in items {
            if names[cat] != nil { buckets[cat, default: []].append(item) } else { rest.append(item) }
        }
        var out: [T] = []
        for id in order { out.append(contentsOf: buckets[id] ?? []) }
        out.append(contentsOf: rest)
        return out
    }

    func movies() async throws -> [VodItem] {
        async let catsTask = categories("get_vod_categories")
        let streamsAny: Any = try await json("get_vod_streams")
        let cats = await catsTask
        guard let streams = streamsAny as? [[String: Any]] else { throw AppError.format }
        var items: [(cat: String, item: VodItem)] = []
        items.reserveCapacity(streams.count)
        for s in streams {
            guard let sid = jstr(s["stream_id"]) else { continue }
            let catId = jstr(s["category_id"]) ?? ""
            let ext = jstr(s["container_extension"])?.trimmed.lowercased()
            let item = VodItem(
                id: "v\(sid)",
                key: "v\(sid)",
                name: jstr(s["name"])?.trimmed ?? sid,
                group: cats.names[catId] ?? "",
                poster: jstr(s["stream_icon"]),
                url: fileURL(kind: "movie", id: sid, ext: (ext?.isEmpty == false ? ext! : "mp4")),
                streamId: sid,
                rating: jstr(s["rating"]).flatMap { Double($0) },
                added: jstr(s["added"]).flatMap { Double($0) },
                year: jstr(s["year"]) ?? jstr(s["releaseDate"]) ?? jstr(s["release_date"])
            )
            items.append((catId, item))
        }
        return ordered(items, order: cats.order, names: cats.names)
    }

    func series() async throws -> [SeriesItem] {
        async let catsTask = categories("get_series_categories")
        let listAny: Any = try await json("get_series")
        let cats = await catsTask
        guard let list = listAny as? [[String: Any]] else { throw AppError.format }
        var items: [(cat: String, item: SeriesItem)] = []
        items.reserveCapacity(list.count)
        for s in list {
            guard let sid = jstr(s["series_id"]) else { continue }
            let catId = jstr(s["category_id"]) ?? ""
            let year = (jstr(s["releaseDate"]) ?? jstr(s["release_date"]) ?? jstr(s["year"])).map { String($0.prefix(4)) }
            let item = SeriesItem(
                id: "s\(sid)",
                name: jstr(s["name"])?.trimmed ?? sid,
                group: cats.names[catId] ?? "",
                poster: jstr(s["cover"]),
                seriesId: sid,
                rating: jstr(s["rating"]).flatMap { Double($0) },
                plot: jstr(s["plot"]),
                year: year,
                episodes: nil,
                added: jstr(s["last_modified"]).flatMap { Double($0) }
            )
            items.append((catId, item))
        }
        return ordered(items, order: cats.order, names: cats.names)
    }

    /// Film ayrıntısı (özet, oyuncular, süre, arka plan).
    func movieInfo(_ streamId: String) async throws -> MediaDetails {
        guard let url = apiURL("get_vod_info", extra: [URLQueryItem(name: "vod_id", value: streamId)]) else { throw AppError.badAddress }
        let data = try await Net.data(url)
        let any = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        guard let root = any as? [String: Any] else { throw AppError.format }
        return MediaDetails(info: root["info"] as? [String: Any] ?? [:])
    }

    /// Dizi ayrıntısı ve bölümleri.
    func seriesInfo(_ seriesId: String) async throws -> (details: MediaDetails, episodes: [Episode]) {
        guard let url = apiURL("get_series_info", extra: [URLQueryItem(name: "series_id", value: seriesId)]) else { throw AppError.badAddress }
        let data = try await Net.data(url)
        let any = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        guard let root = any as? [String: Any] else { throw AppError.format }
        let details = MediaDetails(info: root["info"] as? [String: Any] ?? [:])

        // "episodes" çoğunlukla {"1": [...], "2": [...]}, bazı panellerde düz dizi
        var raw: [[String: Any]] = []
        if let dict = root["episodes"] as? [String: Any] {
            for (_, v) in dict {
                if let arr = v as? [[String: Any]] { raw.append(contentsOf: arr) }
            }
        } else if let arr = root["episodes"] as? [Any] {
            for v in arr {
                if let a = v as? [[String: Any]] { raw.append(contentsOf: a) } else if let d = v as? [String: Any] { raw.append(d) }
            }
        }
        var eps: [Episode] = []
        for e in raw {
            guard let eid = jstr(e["id"]) else { continue }
            let info = e["info"] as? [String: Any] ?? [:]
            let ext = jstr(e["container_extension"])?.trimmed.lowercased()
            let season = Int(jstr(e["season"]) ?? "") ?? Int(jstr(info["season"]) ?? "") ?? 1
            let num = Int(jstr(e["episode_num"]) ?? "") ?? 0
            var title = jstr(e["title"])?.trimmed ?? ""
            if title.isEmpty { title = loc("Bölüm \(num)", "Episode \(num)") }
            eps.append(Episode(
                id: "e\(eid)",
                season: season,
                number: num,
                title: title,
                url: fileURL(kind: "series", id: eid, ext: (ext?.isEmpty == false ? ext! : "mp4")),
                plot: jstr(info["plot"]),
                image: jstr(info["movie_image"]),
                durationSecs: jstr(info["duration_secs"]).flatMap { Double($0) }
            ))
        }
        eps.sort { ($0.season, $0.number) < ($1.season, $1.number) }
        return (details, eps)
    }

    /// Canlı yayın biçimi: Ayarlar > Akış biçimi (ts varsayılan, VLC sorunsuz açar; m3u8 = HLS)
    private func streamExtension(_ ext: String?) -> String {
        let pref = UserDefaults.standard.string(forKey: "live_format") ?? "ts"
        if pref == "m3u8" { return "m3u8" }
        guard let e = ext?.trimmed.lowercased(), !e.isEmpty else { return "ts" }
        return e
    }

    /// Yayın akışı (XMLTV) adresi
    var xmltvURL: String? {
        guard var comps = URLComponents(string: server + "/xmltv.php") else { return nil }
        comps.queryItems = [URLQueryItem(name: "username", value: username),
                            URLQueryItem(name: "password", value: password)]
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return comps.url?.absoluteString
    }

    /// Tek kanalın kısa yayın akışı (başlık ve açıklama base64 gelir)
    func shortEPG(streamId: String, limit: Int = 20) async throws -> [EPGProgram] {
        guard let url = apiURL("get_short_epg", extra: [URLQueryItem(name: "stream_id", value: streamId),
                                                        URLQueryItem(name: "limit", value: String(limit))]) else {
            throw AppError.badAddress
        }
        let data = try await Net.data(url)
        guard let root = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [String: Any],
              let list = root["epg_listings"] as? [[String: Any]] else { return [] }
        func b64(_ v: Any?) -> String? {
            guard let s = jstr(v), let d = Data(base64Encoded: s), let t = String(data: d, encoding: .utf8) else { return jstr(v) }
            return t
        }
        var out: [EPGProgram] = []
        for e in list {
            guard let s = jstr(e["start_timestamp"]).flatMap({ Double($0) }),
                  let en = jstr(e["stop_timestamp"]).flatMap({ Double($0) }) else { continue }
            let title = b64(e["title"])?.trimmed ?? "—"
            let desc = b64(e["description"])?.trimmed
            out.append(EPGProgram(start: s, end: en, title: title.isEmpty ? "—" : title,
                                  desc: (desc?.isEmpty ?? true) ? nil : String(desc!.prefix(400))))
        }
        return out.sorted { $0.start < $1.start }
    }

    private static let pathAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#")
        return set
    }()

    func streamURL(id: String, ext: String = "ts") -> String {
        fileURL(kind: "live", id: id, ext: ext)
    }

    /// Tekrar izle adresi: /timeshift/kullanıcı/şifre/dakika/YYYY-MM-DD:HH-mm/kanal.ts (sunucu saatiyle)
    func catchupURL(streamId: String, start: Date, minutes: Int, timeZone: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd:HH-mm"
        let u = username.addingPercentEncoding(withAllowedCharacters: XtreamAPI.pathAllowed) ?? username
        let p = password.addingPercentEncoding(withAllowedCharacters: XtreamAPI.pathAllowed) ?? password
        return "\(server)/timeshift/\(u)/\(p)/\(minutes)/\(f.string(from: start))/\(streamId).ts"
    }

    /// kind: "live", "movie" ya da "series"
    func fileURL(kind: String, id: String, ext: String) -> String {
        let u = username.addingPercentEncoding(withAllowedCharacters: XtreamAPI.pathAllowed) ?? username
        let p = password.addingPercentEncoding(withAllowedCharacters: XtreamAPI.pathAllowed) ?? password
        return "\(server)/\(kind)/\(u)/\(p)/\(id).\(ext)"
    }
}

/// Film/dizi ayrıntısı (Xtream "info" alanından).
struct MediaDetails {
    var plot: String?
    var cast: String?
    var director: String?
    var genre: String?
    var year: String?
    var durationSecs: Double?
    var rating: Double?
    var backdrop: String?
    var poster: String?
    var trailer: String?
    var tmdbId: Int?

    init(info: [String: Any]) {
        func s(_ k: String) -> String? {
            guard let v = jstr(info[k])?.trimmed, !v.isEmpty else { return nil }
            return v
        }
        plot = s("plot") ?? s("description")
        cast = s("cast") ?? s("actors")
        director = s("director")
        genre = s("genre")
        year = (s("releasedate") ?? s("releaseDate") ?? s("release_date") ?? s("year")).map { String($0.prefix(4)) }
        durationSecs = s("duration_secs").flatMap { Double($0) }
        if durationSecs == nil, let d = s("duration") {
            // "01:52:30" biçimi
            let parts = d.split(separator: ":").compactMap { Double($0) }
            if parts.count == 3 { durationSecs = parts[0] * 3600 + parts[1] * 60 + parts[2] }
        }
        rating = s("rating").flatMap { Double($0) }
        if let arr = info["backdrop_path"] as? [Any], let first = arr.first.flatMap({ jstr($0) }), !first.isEmpty {
            backdrop = first
        } else {
            backdrop = s("backdrop_path")
        }
        poster = s("movie_image") ?? s("cover_big") ?? s("cover")
        trailer = s("youtube_trailer")
        tmdbId = (s("tmdb_id") ?? s("tmdb")).flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
    }

    init() {}
}
