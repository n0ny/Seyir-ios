import Foundation
import SwiftUI

/// Listeler, kanallar, favoriler ve son izlenenler.
/// Liste adresi, kullanıcı adı ve şifre yalnızca bu cihazda saklanır; hiçbir yere gönderilmez.
@MainActor
final class AppStore: ObservableObject {
    static let demoURL = "https://barisguresci.com.tr/seyir/demo.m3u"

    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var activeId: String?
    @Published private(set) var channels: [Channel] = []
    @Published private(set) var groups: [String] = []
    @Published private(set) var loading = false
    @Published var loadError: String?
    @Published private(set) var favorites: Set<String> = []
    @Published private(set) var recents: [String] = []
    @Published private(set) var account: AccountInfo?

    private(set) var byKey: [String: Channel] = [:]
    private var loadTask: Task<Void, Never>?

    var active: Playlist? { playlists.first { $0.id == activeId } }

    init() {
        playlists = Disk.load([Playlist].self, from: "playlists.json") ?? []
        activeId = UserDefaults.standard.string(forKey: "active_playlist")
        if active == nil { activeId = playlists.first?.id }
        if let p = active {
            restoreState(for: p)
            if let cached = Disk.loadCache([Channel].self, from: cacheName(p)) {
                apply(cached)
            }
            reload()
        }
    }

    // MARK: - Listeler

    /// Bağlantıyı dener; başarılıysa kanalları döndürür (liste eklenmeden önce).
    nonisolated static func fetch(_ p: Playlist) async throws -> (channels: [Channel], account: AccountInfo?) {
        switch p.kind {
        case .xtream:
            let api = XtreamAPI(p)
            let acc = try await api.login()
            let list = try await api.liveChannels()
            return (list, acc)
        case .m3u:
            guard let url = URL(string: p.server.trimmed), url.scheme != nil else { throw AppError.badAddress }
            let data = try await Net.data(url)
            let text = String(decoding: data, as: UTF8.self)
            let list = M3UParser.parse(text)
            if list.isEmpty { throw AppError.empty }
            return (list, nil)
        }
    }

    func add(_ p: Playlist, channels list: [Channel], account acc: AccountInfo?) {
        playlists.append(p)
        Disk.save(playlists, to: "playlists.json")
        select(p, prefetched: list, account: acc)
    }

    func select(_ p: Playlist, prefetched: [Channel]? = nil, account acc: AccountInfo? = nil) {
        loadTask?.cancel()
        activeId = p.id
        UserDefaults.standard.set(p.id, forKey: "active_playlist")
        restoreState(for: p)
        loadError = nil
        if let list = prefetched {
            if let acc { account = acc; saveState() }
            apply(list)
            Disk.saveCache(list, to: cacheName(p))
            loading = false
        } else {
            apply(Disk.loadCache([Channel].self, from: cacheName(p)) ?? [])
            reload()
        }
    }

    func remove(_ p: Playlist) {
        playlists.removeAll { $0.id == p.id }
        Disk.save(playlists, to: "playlists.json")
        Disk.remove("state-\(p.id).json")
        Disk.removeCache(cacheName(p))
        if activeId == p.id {
            loadTask?.cancel()
            channels = []
            groups = []
            byKey = [:]
            account = nil
            favorites = []
            recents = []
            if let first = playlists.first {
                select(first)
            } else {
                activeId = nil
                UserDefaults.standard.removeObject(forKey: "active_playlist")
            }
        }
    }

    func rename(_ p: Playlist, to name: String) {
        guard let i = playlists.firstIndex(where: { $0.id == p.id }) else { return }
        let n = name.trimmed
        guard !n.isEmpty else { return }
        playlists[i].name = n
        Disk.save(playlists, to: "playlists.json")
    }

    /// Etkin listeyi sunucudan yeniden yükler (önbellek ekranda kalır).
    func reload() {
        guard let p = active else { return }
        loadTask?.cancel()
        loading = true
        loadError = nil
        loadTask = Task { [weak self] in
            do {
                let result = try await AppStore.fetch(p)
                guard !Task.isCancelled, let self, self.activeId == p.id else { return }
                if let acc = result.account { self.account = acc; self.saveState() }
                self.apply(result.channels)
                self.loading = false
                Disk.saveCache(result.channels, to: self.cacheName(p))
            } catch {
                guard !Task.isCancelled, let self, self.activeId == p.id else { return }
                self.loading = false
                self.loadError = error.localizedDescription
            }
        }
    }

    // MARK: - Favoriler / son izlenenler

    func isFavorite(_ ch: Channel) -> Bool { favorites.contains(ch.key) }

    func toggleFavorite(_ ch: Channel) {
        if favorites.contains(ch.key) {
            favorites.remove(ch.key)
        } else {
            favorites.insert(ch.key)
        }
        saveState()
    }

    func markWatched(_ ch: Channel) {
        recents.removeAll { $0 == ch.key }
        recents.insert(ch.key, at: 0)
        if recents.count > 40 { recents.removeLast(recents.count - 40) }
        saveState()
    }

    func clearRecents() {
        recents = []
        saveState()
    }

    var favoriteChannels: [Channel] {
        channels.filter { favorites.contains($0.key) }
    }

    var recentChannels: [Channel] {
        recents.compactMap { byKey[$0] }
    }

    // MARK: - İç işler

    private func apply(_ list: [Channel]) {
        channels = list
        var seen = Set<String>()
        var order: [String] = []
        var map: [String: Channel] = [:]
        map.reserveCapacity(list.count)
        for ch in list {
            if !seen.contains(ch.group) {
                seen.insert(ch.group)
                order.append(ch.group)
            }
            if map[ch.key] == nil { map[ch.key] = ch }
        }
        // "Diğer" (grupsuz) en sona
        if let i = order.firstIndex(of: ""), order.count > 1 {
            order.remove(at: i)
            order.append("")
        }
        groups = order
        byKey = map
    }

    private func cacheName(_ p: Playlist) -> String { "channels-\(p.id).json" }

    private func restoreState(for p: Playlist) {
        let st = Disk.load(PlaylistState.self, from: "state-\(p.id).json") ?? PlaylistState()
        favorites = Set(st.favorites)
        recents = st.recents
        account = st.account
    }

    private func saveState() {
        guard let id = activeId else { return }
        let st = PlaylistState(favorites: Array(favorites), recents: recents, account: account)
        Disk.save(st, to: "state-\(id).json")
    }
}

/// Basit JSON dosya kaydı. Ayarlar: Application Support (yedeklenmez), kanal önbelleği: Caches.
enum Disk {
    private static var supportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Seyir", isDirectory: true)
        if !FileManager.default.fileExists(atPath: base.path) {
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            var b = base
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? b.setResourceValues(values)
        }
        return base
    }

    private static var cacheDir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Seyir", isDirectory: true)
        if !FileManager.default.fileExists(atPath: base.path) {
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        }
        return base
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        read(type, at: supportDir.appendingPathComponent(name))
    }

    static func save<T: Encodable>(_ value: T, to name: String) {
        write(value, at: supportDir.appendingPathComponent(name))
    }

    static func remove(_ name: String) {
        try? FileManager.default.removeItem(at: supportDir.appendingPathComponent(name))
    }

    static func loadCache<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        read(type, at: cacheDir.appendingPathComponent(name))
    }

    static func saveCache<T: Encodable>(_ value: T, to name: String) {
        write(value, at: cacheDir.appendingPathComponent(name))
    }

    static func removeCache(_ name: String) {
        try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent(name))
    }

    private static func read<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func write<T: Encodable>(_ value: T, at url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
