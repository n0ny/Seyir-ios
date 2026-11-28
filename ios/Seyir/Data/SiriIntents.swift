import Foundation
import AppIntents

/// Siri ve Kestirmeler: "Seyir IPTV ile TRT 1 aç", "Seyir IPTV son kanalı aç".
/// Kanal listesi etkin listenin cihazdaki kopyasından okunur.
enum IntentData {
    struct Snapshot {
        let playlistId: String
        let channels: [Channel]
        let favorites: Set<String>
        let recents: [String]
    }

    static func load() -> Snapshot? {
        let playlists = Disk.load([Playlist].self, from: "playlists.json") ?? []
        let activeId = UserDefaults.standard.string(forKey: "active_playlist") ?? playlists.first?.id
        guard let pid = activeId,
              let lib = Disk.loadCache(LibraryData.self, from: "library-\(pid).json") else { return nil }
        let st = Disk.load(PlaylistState.self, from: "state-\(pid).json") ?? PlaylistState()
        let locks = Set(st.locks ?? [])
        // Kilitli kanallar Siri'ye açılmaz
        let visible = lib.channels.filter {
            !locks.contains(LockKey.channel($0)) && !locks.contains(LockKey.group(.live, $0.group))
        }
        return Snapshot(playlistId: pid, channels: visible, favorites: Set(st.favorites), recents: st.recents)
    }
}

struct ChannelEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Kanal"
    static var defaultQuery = ChannelQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct ChannelQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ChannelEntity] {
        guard let snap = IntentData.load() else { return [] }
        let ids = Set(identifiers)
        return snap.channels.filter { ids.contains($0.key) }.map { ChannelEntity(id: $0.key, name: $0.name) }
    }

    func entities(matching string: String) async throws -> [ChannelEntity] {
        guard let snap = IntentData.load() else { return [] }
        let q = string.searchKey
        return Array(snap.channels.filter { $0.sk.contains(q) }.prefix(25)).map { ChannelEntity(id: $0.key, name: $0.name) }
    }

    /// Önerilenler: favori kanallar, yoksa son izlenenler
    func suggestedEntities() async throws -> [ChannelEntity] {
        guard let snap = IntentData.load() else { return [] }
        var list = snap.channels.filter { snap.favorites.contains($0.key) }
        if list.isEmpty {
            let byKey = Dictionary(snap.channels.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            list = snap.recents.compactMap { byKey[$0] }
        }
        return Array(list.prefix(30)).map { ChannelEntity(id: $0.key, name: $0.name) }
    }
}

struct OpenChannelIntent: AppIntent {
    static var title: LocalizedStringResource = "Kanal aç"
    static var description = IntentDescription("Seyir IPTV'de seçtiğin kanalı açar.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Kanal")
    var channel: ChannelEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        if let snap = IntentData.load() {
            NotificationRouter.shared.openChannel = (snap.playlistId, channel.id)
        }
        return .result()
    }
}

struct OpenLastChannelIntent: AppIntent {
    static var title: LocalizedStringResource = "Son kanalı aç"
    static var description = IntentDescription("Seyir IPTV'de en son izlediğin kanalı açar.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        if let snap = IntentData.load(), let key = snap.recents.first {
            NotificationRouter.shared.openChannel = (snap.playlistId, key)
        }
        return .result()
    }
}

struct SeyirShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenChannelIntent(), phrases: [
            "\(.applicationName) ile \(\.$channel) aç",
            "\(.applicationName) ile \(\.$channel) izle",
            "Open \(\.$channel) in \(.applicationName)",
        ])
        AppShortcut(intent: OpenLastChannelIntent(), phrases: [
            "\(.applicationName) son kanalı aç",
            "\(.applicationName) ile kaldığım yerden izle",
            "Open the last channel in \(.applicationName)",
        ])
    }
}
