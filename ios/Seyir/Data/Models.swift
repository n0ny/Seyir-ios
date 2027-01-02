import Foundation

enum PlaylistKind: String, Codable {
    case xtream
    case m3u
}

/// Kullanıcının eklediği liste. Bilgiler yalnızca cihazda saklanır.
struct Playlist: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var kind: PlaylistKind
    /// Xtream: sunucu adresi (http://alan:port). M3U: liste bağlantısı.
    var server: String
    var username: String = ""
    var password: String = ""

    /// Dosyadan eklenen liste: adres yerine dosya adı tutulur, dosyanın kopyası cihazda saklanır
    static let fileScheme = "dosya:"
    var isFile: Bool { kind == .m3u && server.hasPrefix(Playlist.fileScheme) }
    var fileName: String { String(server.dropFirst(Playlist.fileScheme.count)) }
    /// Saklanan kopyanın adı
    var fileCopyName: String { "liste-\(id).m3u" }

    var kindLabel: String {
        if kind == .xtream { return "Xtream Codes" }
        return isFile ? loc("Dosya", "File") : "M3U"
    }
}

struct Channel: Codable, Identifiable, Hashable {
    /// Listede benzersiz kimlik (ForEach için).
    var id: String
    /// Favori ve son izlenenler için kalıcı anahtar (Xtream: x<stream_id>, M3U: yayın adresi).
    var key: String
    var name: String
    /// Boş ise "Diğer" olarak gösterilir.
    var group: String
    var logo: String?
    var url: String
    var epgId: String?
    /// Arama anahtarı (Türkçe karakter duyarsız), bir kez hesaplanır.
    var sk: String
    /// Tekrar izle (Xtream tv_archive): kaç gün geriye
    var archiveDays: Int?

    init(id: String, key: String, name: String, group: String, logo: String?, url: String, epgId: String?,
         archiveDays: Int? = nil) {
        self.archiveDays = archiveDays
        self.id = id
        self.key = key
        self.name = name
        self.group = group
        self.logo = logo
        self.url = url
        self.epgId = epgId
        self.sk = name.searchKey
    }

    var groupTitle: String { Channel.groupTitle(group) }

    static func groupTitle(_ g: String) -> String {
        g.isEmpty ? loc("Diğer", "Other") : g
    }

    var logoURL: URL? {
        guard let l = logo?.trimmed, !l.isEmpty else { return nil }
        return URL(string: l)
    }
}

struct AccountInfo: Codable, Equatable {
    var status: String?
    var expiry: Date?
    /// Sunucunun saat dilimi (tekrar izle adresi için)
    var timezone: String?
}

/// Film (Xtream VOD ya da M3U'daki film adresi).
struct VodItem: Codable, Identifiable, Hashable {
    /// "v<stream_id>" (Xtream) ya da "vm<sıra>" (M3U)
    var id: String
    /// Kalıcı anahtar: Xtream "v<stream_id>", M3U yayın adresi
    var key: String
    var name: String
    var group: String
    var poster: String?
    var url: String
    var streamId: String?
    var rating: Double?
    var added: Double?
    var sk: String
    var year: String?

    init(id: String, key: String, name: String, group: String, poster: String?, url: String,
         streamId: String?, rating: Double?, added: Double?, year: String? = nil) {
        self.year = year
        self.id = id
        self.key = key
        self.name = name
        self.group = group
        self.poster = poster
        self.url = url
        self.streamId = streamId
        self.rating = rating
        self.added = added
        self.sk = name.searchKey
    }

    var posterURL: URL? {
        guard let p = poster?.trimmed, !p.isEmpty else { return nil }
        return URL(string: p)
    }
}

/// Dizi. Xtream'de bölümler detay sayfasında sunucudan gelir; M3U'da bölümler listeden çıkarılır.
struct SeriesItem: Codable, Identifiable, Hashable {
    /// "s<series_id>" (Xtream) ya da "sm<ad>" (M3U)
    var id: String
    var name: String
    var group: String
    var poster: String?
    var seriesId: String?
    var rating: Double?
    var plot: String?
    var year: String?
    /// Yalnız M3U dizilerinde dolu
    var episodes: [Episode]?
    var sk: String
    /// Son bölümün eklendiği an (Xtream last_modified)
    var added: Double?

    init(id: String, name: String, group: String, poster: String?, seriesId: String?,
         rating: Double?, plot: String?, year: String?, episodes: [Episode]?, added: Double? = nil) {
        self.added = added
        self.id = id
        self.name = name
        self.group = group
        self.poster = poster
        self.seriesId = seriesId
        self.rating = rating
        self.plot = plot
        self.year = year
        self.episodes = episodes
        self.sk = name.searchKey
    }

    var posterURL: URL? {
        guard let p = poster?.trimmed, !p.isEmpty else { return nil }
        return URL(string: p)
    }
}

struct Episode: Codable, Identifiable, Hashable {
    /// Kalıcı anahtar: "e<episode_id>" (Xtream) ya da yayın adresi (M3U)
    var id: String
    var season: Int
    var number: Int
    var title: String
    var url: String
    var plot: String?
    var image: String?
    var durationSecs: Double?

    var code: String {
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        return "S\(two(season))E\(two(number))"
    }
}

/// Kaldığın yer.
struct WatchProgress: Codable, Hashable {
    var position: Double
    var duration: Double
    var updated: Double

    var fraction: Double { duration > 0 ? min(max(position / duration, 0), 1) : 0 }
}

/// Bir listenin kanal, film ve dizileri (önbellek).
struct LibraryData: Codable {
    var channels: [Channel] = []
    var movies: [VodItem] = []
    var series: [SeriesItem] = []
    /// Yayın akışı (XMLTV) adresi: Xtream xmltv.php ya da M3U başlığındaki url-tvg
    var epgURL: String?
}

/// Liste başına favoriler, son izlenenler, kaldığın yerler.
/// Sonradan eklenen alanlar isteğe bağlı (eski kayıtlar sorunsuz okunsun diye).
struct PlaylistState: Codable {
    var favorites: [String] = []
    var recents: [String] = []
    var account: AccountInfo?
    var progress: [String: WatchProgress]?
    /// dizi kimliği → son izlenen bölüm anahtarı
    var lastEpisode: [String: String]?
    var locks: [String]?
    /// Kategori düzeni: "live", "vod", "ser"
    var categories: [String: CategoryLayout]?
    /// dizi kimliği → son izlenen bölümün adı ve görseli
    var episodeMarks: [String: EpisodeMark]?
    /// Ana sayfadaki kartlar için geniş görseller: "m:<film>" / "s:<dizi>" → adres
    var backdrops: [String: String]?
}
