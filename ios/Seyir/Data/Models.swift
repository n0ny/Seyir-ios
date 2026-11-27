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

    init(id: String, key: String, name: String, group: String, logo: String?, url: String, epgId: String?) {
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
}

/// Liste başına favoriler ve son izlenenler.
struct PlaylistState: Codable {
    var favorites: [String] = []
    var recents: [String] = []
    var account: AccountInfo?
}
