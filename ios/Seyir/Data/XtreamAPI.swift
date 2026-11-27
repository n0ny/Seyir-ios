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

    var errorDescription: String? {
        switch self {
        case .badAddress: return loc("Adres geçersiz. Örnek: http://alanadi.com:8080", "Invalid address. Example: http://domain.com:8080")
        case .auth: return loc("Kullanıcı adı ya da şifre hatalı.", "Wrong username or password.")
        case .expired: return loc("Aboneliğin sona ermiş ya da hesap etkin değil.", "Your subscription has expired or the account is not active.")
        case .http(let code): return loc("Sunucu yanıt vermedi (hata \(code)).", "The server did not respond (error \(code)).")
        case .format: return loc("Sunucudan beklenmeyen yanıt geldi.", "Unexpected response from the server.")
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

    private func apiURL(_ action: String?) -> URL? {
        guard var comps = URLComponents(string: server + "/player_api.php") else { return nil }
        var items = [URLQueryItem(name: "username", value: username),
                     URLQueryItem(name: "password", value: password)]
        if let action { items.append(URLQueryItem(name: "action", value: action)) }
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
        return AccountInfo(status: status, expiry: expiry)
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
                epgId: jstr(s["epg_channel_id"])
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

    private func streamExtension(_ ext: String?) -> String {
        // Canlı yayınlarda varsayılan .ts (VLC sorunsuz açar)
        guard let e = ext?.trimmed.lowercased(), !e.isEmpty else { return "ts" }
        return e
    }

    private static let pathAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#")
        return set
    }()

    func streamURL(id: String, ext: String = "ts") -> String {
        let u = username.addingPercentEncoding(withAllowedCharacters: XtreamAPI.pathAllowed) ?? username
        let p = password.addingPercentEncoding(withAllowedCharacters: XtreamAPI.pathAllowed) ?? password
        return "\(server)/live/\(u)/\(p)/\(id).\(ext)"
    }
}
