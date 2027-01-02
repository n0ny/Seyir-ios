import Foundation
import SwiftUI

/// Listeler, kanallar, filmler, diziler, favoriler, son izlenenler, kaldığın yerler ve kilitler.
/// Liste adresi, kullanıcı adı ve şifre yalnızca bu cihazda saklanır; hiçbir yere gönderilmez.
@MainActor
final class AppStore: ObservableObject {
    static let demoURL = "https://barisguresci.com.tr/seyir/demo.m3u"

    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var activeId: String?
    @Published private(set) var channels: [Channel] = []
    @Published private(set) var groups: [String] = []
    @Published private(set) var movies: [VodItem] = []
    @Published private(set) var movieGroups: [String] = []
    @Published private(set) var series: [SeriesItem] = []
    @Published private(set) var seriesGroups: [String] = []
    @Published private(set) var loading = false
    @Published var loadError: String?
    @Published private(set) var favorites: Set<String> = []
    @Published private(set) var recents: [String] = []
    @Published private(set) var account: AccountInfo?
    @Published private(set) var progress: [String: WatchProgress] = [:]
    @Published private(set) var lastEpisode: [String: String] = [:]
    @Published private(set) var locks: Set<String> = []
    private(set) var episodeMarks: [String: EpisodeMark] = [:]
    /// Film/dizi sayfasında ya da ana sayfada bulunan geniş görseller
    @Published private(set) var backdrops: [String: String] = [:]
    /// Bu oturumda geniş görseli aranıp bulunamayanlar
    private var noBackdrop: Set<String> = []
    /// Ana sayfadaki "yeni eklenenler"
    @Published private(set) var feed = HomeFeed()
    private var feedRun = 0
    /// Etkin listenin yayın akışı adresi
    @Published private(set) var epgURL: String?
    /// Kategori düzeni (sıra ve gizlenenler): "live", "vod", "ser"
    @Published private(set) var layouts: [String: CategoryLayout] = [:]
    /// Az önce gizlenen kategori ("Geri al" bandı için)
    @Published private(set) var justHidden: HiddenCategory?
    // Film ve dizi sıralaması
    @Published private(set) var movieSort = LibrarySort(rawValue: UserDefaults.standard.string(forKey: "sort_movies") ?? "") ?? .list
    @Published private(set) var seriesSort = LibrarySort(rawValue: UserDefaults.standard.string(forKey: "sort_series") ?? "") ?? .list
    @Published private var sortedMovies: [VodItem]?
    @Published private var sortedSeries: [SeriesItem]?
    /// Bu listede anlamlı olan sıralamalar
    private(set) var movieSortOptions: [LibrarySort] = [.list, .name]
    private(set) var seriesSortOptions: [LibrarySort] = [.list, .name]
    private var movieSortRun = 0
    private var seriesSortRun = 0

    private(set) var byKey: [String: Channel] = [:]
    /// Film anahtarı / dizi kimliği → listedeki yeri (ana sayfa on binlerce filmi her çizimde taramasın)
    private var movieIndex: [String: Int] = [:]
    private var seriesIndex: [String: Int] = [:]
    /// Grup başına adet (çiplerde gösterilir)
    private(set) var groupCounts: [String: Int] = [:]
    private(set) var movieGroupCounts: [String: Int] = [:]
    private(set) var seriesGroupCounts: [String: Int] = [:]
    private var loadTask: Task<Void, Never>?

    var active: Playlist? { playlists.first { $0.id == activeId } }

    /// Demo dışındaki listeler (ücretsiz sürümde 1 liste)
    var userListCount: Int { playlists.filter { $0.server != AppStore.demoURL }.count }

    init() {
        playlists = Disk.load([Playlist].self, from: "playlists.json") ?? []
        activeId = UserDefaults.standard.string(forKey: "active_playlist")
        if active == nil { activeId = playlists.first?.id }
        if let p = active {
            restoreState(for: p)
            if let cached = Disk.loadCache(LibraryData.self, from: cacheName(p)) {
                apply(cached)
            }
            reload()
        }
    }

    /// Yedekten geri yükledikten sonra listeleri diskten yeniden oku
    func reloadFromDisk() {
        loadTask?.cancel()
        playlists = Disk.load([Playlist].self, from: "playlists.json") ?? []
        let want = UserDefaults.standard.string(forKey: "active_playlist")
        if let p = playlists.first(where: { $0.id == want }) ?? playlists.first {
            select(p)
        } else {
            activeId = nil
            apply(LibraryData())
        }
    }

    // MARK: - Listeler

    /// Bağlantıyı dener; başarılıysa kanal, film ve dizileri döndürür (liste eklenmeden önce).
    nonisolated static func fetch(_ p: Playlist) async throws -> (library: LibraryData, account: AccountInfo?) {
        switch p.kind {
        case .xtream:
            let api = XtreamAPI(p)
            let acc = try await api.login()
            async let liveTask = api.liveChannels()
            // Film ve diziler gelmezse canlı kanallar yine de açılsın
            async let moviesTask = try? api.movies()
            async let seriesTask = try? api.series()
            let live = try await liveTask
            let mv = await moviesTask ?? []
            let sr = await seriesTask ?? []
            return (LibraryData(channels: live, movies: mv, series: sr, epgURL: api.xmltvURL), acc)
        case .m3u where p.isFile:
            guard let data = Disk.data(p.fileCopyName) else { throw AppError.fileMissing }
            return (try readList(data), nil)
        case .m3u:
            guard let url = URL(string: p.server.trimmed), url.scheme != nil else { throw AppError.badAddress }
            let data = try await Net.data(url)
            let text = String(decoding: data, as: UTF8.self)
            let all = M3UParser.parse(text)
            if all.isEmpty { throw AppError.empty }
            var lib = M3UParser.split(all)
            lib.epgURL = M3UParser.headerEPG(text)
            return (lib, nil)
        }
    }

    /// Yeni eklenen liste. Adres açılmazsa bir kez öteki hâliyle (http ↔ https) denenir; hangisi açıldıysa liste onunla kaydedilir.
    nonisolated static func fetchNew(_ p: Playlist) async throws -> (playlist: Playlist, library: LibraryData, account: AccountInfo?) {
        do {
            let r = try await fetch(p)
            return (p, r.library, r.account)
        } catch let first {
            guard !p.isFile, p.server != demoURL, Errors.maybeWrongScheme(first) else { throw first }
            var other = p
            if p.server.lowercased().hasPrefix("https://") {
                other.server = "http://" + p.server.dropFirst(8)
            } else if p.server.lowercased().hasPrefix("http://") {
                other.server = "https://" + p.server.dropFirst(7)
            } else {
                throw first
            }
            do {
                let r = try await fetch(other)
                return (other, r.library, r.account)
            } catch let second {
                throw Errors.moreHelpful(first, second)
            }
        }
    }

    /// Dosyadaki listeyi okur; kanal yoksa hata verir
    nonisolated static func readList(_ data: Data) throws -> LibraryData {
        let text = M3UParser.text(from: data)
        let all = M3UParser.parse(text)
        if all.isEmpty { throw AppError.notList }
        var lib = M3UParser.split(all)
        lib.epgURL = M3UParser.headerEPG(text)
        return lib
    }

    /// Dosyadan eklenen listenin dosyasını değiştirir. Yeni dosya okunamazsa eski liste aynen kalır.
    func replaceFile(of p: Playlist, data: Data, name: String) async throws {
        _ = try await Task.detached(priority: .userInitiated) { try AppStore.readList(data) }.value
        guard let i = playlists.firstIndex(where: { $0.id == p.id }) else { return }
        try Disk.saveData(data, to: p.fileCopyName)
        playlists[i].server = Playlist.fileScheme + name
        Disk.save(playlists, to: "playlists.json")
        if activeId == p.id { reload() } else { Disk.removeCache(cacheName(p)) }
    }

    func add(_ p: Playlist, library: LibraryData, account acc: AccountInfo?) {
        playlists.append(p)
        Disk.save(playlists, to: "playlists.json")
        select(p, prefetched: library, account: acc)
    }

    func select(_ p: Playlist, prefetched: LibraryData? = nil, account acc: AccountInfo? = nil) {
        loadTask?.cancel()
        activeId = p.id
        sortedMovies = nil
        sortedSeries = nil
        feed = HomeFeed()
        justHidden = nil
        UserDefaults.standard.set(p.id, forKey: "active_playlist")
        restoreState(for: p)
        loadError = nil
        if let lib = prefetched {
            if let acc { account = acc; saveState() }
            apply(lib)
            Disk.saveCache(lib, to: cacheName(p))
            loading = false
        } else {
            apply(Disk.loadCache(LibraryData.self, from: cacheName(p)) ?? LibraryData())
            reload()
        }
    }

    func remove(_ p: Playlist) {
        playlists.removeAll { $0.id == p.id }
        Disk.save(playlists, to: "playlists.json")
        Disk.remove("state-\(p.id).json")
        if p.isFile { Disk.remove(p.fileCopyName) }
        Disk.removeCache(cacheName(p))
        if activeId == p.id {
            loadTask?.cancel()
            apply(LibraryData())
            account = nil
            favorites = []
            recents = []
            progress = [:]
            lastEpisode = [:]
            locks = []
            layouts = [:]
            episodeMarks = [:]
            backdrops = [:]
            justHidden = nil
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
                self.apply(result.library)
                self.loading = false
                Disk.saveCache(result.library, to: self.cacheName(p))
            } catch {
                guard !Task.isCancelled, let self, self.activeId == p.id else { return }
                self.loading = false
                self.loadError = Errors.describe(error)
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

    // Film ve dizi favorileri aynı kümede önekle tutulur: "m:" film, "s:" dizi
    func isFavorite(movie m: VodItem) -> Bool { favorites.contains("m:" + m.key) }
    func isFavorite(series s: SeriesItem) -> Bool { favorites.contains("s:" + s.id) }

    func toggleFavorite(movie m: VodItem) { toggleFavoriteKey("m:" + m.key) }
    func toggleFavorite(series s: SeriesItem) { toggleFavoriteKey("s:" + s.id) }

    private func toggleFavoriteKey(_ k: String) {
        if favorites.contains(k) { favorites.remove(k) } else { favorites.insert(k) }
        saveState()
    }

    var favoriteMovies: [VodItem] { moviesInOrder.filter { favorites.contains("m:" + $0.key) } }
    var favoriteSeries: [SeriesItem] { seriesInOrder.filter { favorites.contains("s:" + $0.id) } }

    var favoriteChannels: [Channel] {
        channels.filter { favorites.contains($0.key) }
    }

    var recentChannels: [Channel] {
        recents.compactMap { byKey[$0] }
    }

    // MARK: - Kategori düzeni

    func layout(_ k: LibraryKind) -> CategoryLayout { layouts[k.rawValue] ?? CategoryLayout() }

    /// Sağlayıcının sırası
    func providerGroups(_ k: LibraryKind) -> [String] {
        switch k {
        case .live: return groups
        case .vod: return movieGroups
        case .ser: return seriesGroups
        }
    }

    /// Bir bölümün bütün kategorileri, kullanıcının sırasıyla (gizlenenler dahil)
    func arrangedGroups(_ k: LibraryKind) -> [String] { layout(k).arrange(providerGroups(k)) }

    /// Çip satırında görünen kategoriler
    func shownGroups(_ k: LibraryKind, hideLocked: Bool) -> [String] {
        let hidden = hiddenGroups(k)
        return arrangedGroups(k).filter { !hidden.contains($0) && !(hideLocked && isGroupLocked(k, $0)) }
    }

    func hiddenGroups(_ k: LibraryKind) -> Set<String> { Set(layout(k).hidden) }

    func groupCount(_ k: LibraryKind, _ g: String) -> Int {
        switch k {
        case .live: return groupCounts[g] ?? 0
        case .vod: return movieGroupCounts[g] ?? 0
        case .ser: return seriesGroupCounts[g] ?? 0
        }
    }

    /// "Tümü"nde görünen öğe sayısı (gizlenen kategoriler sayılmaz)
    func shownCount(_ k: LibraryKind) -> Int {
        let total: Int
        switch k {
        case .live: total = channels.count
        case .vod: total = movies.count
        case .ser: total = series.count
        }
        return total - hiddenGroups(k).reduce(0) { $0 + groupCount(k, $1) }
    }

    /// "Tümü" listeleri: gizlenen kategoriler olmadan
    var shownChannels: [Channel] {
        let hidden = hiddenGroups(.live)
        return hidden.isEmpty ? channels : channels.filter { !hidden.contains($0.group) }
    }

    var shownMovies: [VodItem] {
        let hidden = hiddenGroups(.vod)
        return hidden.isEmpty ? moviesInOrder : moviesInOrder.filter { !hidden.contains($0.group) }
    }

    var shownSeries: [SeriesItem] {
        let hidden = hiddenGroups(.ser)
        return hidden.isEmpty ? seriesInOrder : seriesInOrder.filter { !hidden.contains($0.group) }
    }

    func setLayout(_ k: LibraryKind, _ l: CategoryLayout) {
        guard l != layout(k) else { return }
        layouts[k.rawValue] = l
        if let j = justHidden, j.kind == k, !l.hidden.contains(j.name) { justHidden = nil }
        saveState()
    }

    func hideGroup(_ k: LibraryKind, _ g: String) {
        var l = layout(k)
        guard !l.hidden.contains(g) else { return }
        l.hidden.append(g)
        setLayout(k, l)
        justHidden = HiddenCategory(kind: k, name: g)
    }

    func showGroup(_ k: LibraryKind, _ g: String) {
        var l = layout(k)
        l.hidden.removeAll { $0 == g }
        setLayout(k, l)
    }

    func clearJustHidden(_ h: HiddenCategory) { if justHidden == h { justHidden = nil } }

    func moveGroupToFront(_ k: LibraryKind, _ g: String) {
        var l = layout(k)
        l.order = [g] + arrangedGroups(k).filter { $0 != g }
        setLayout(k, l)
    }

    // MARK: - Sıralama

    /// Filmler seçili sırayla (sıralama bitene kadar listedeki sırayla)
    var moviesInOrder: [VodItem] { sortedMovies ?? movies }
    var seriesInOrder: [SeriesItem] { sortedSeries ?? series }

    func sort(_ k: LibraryKind) -> LibrarySort {
        let s = k == .ser ? seriesSort : movieSort
        return sortOptions(k).contains(s) ? s : .list
    }

    func sortOptions(_ k: LibraryKind) -> [LibrarySort] { k == .ser ? seriesSortOptions : movieSortOptions }

    func setSort(_ k: LibraryKind, _ s: LibrarySort) {
        if k == .ser {
            seriesSort = s
            UserDefaults.standard.set(s.rawValue, forKey: "sort_series")
        } else {
            movieSort = s
            UserDefaults.standard.set(s.rawValue, forKey: "sort_movies")
        }
        resort(k)
    }

    /// Büyük listelerde ekran donmasın diye arka planda sıralanır
    private func resort(_ k: LibraryKind) {
        let how = sort(k), language = Lang.current
        if k == .ser {
            seriesSortRun += 1
            let run = seriesSortRun, all = series
            guard how != .list, !all.isEmpty else { sortedSeries = nil; return }
            Task { [weak self] in
                let out = await Task.detached(priority: .userInitiated) { LibraryOrder.series(all, how, language: language) }.value
                guard let self, self.seriesSortRun == run else { return }
                self.sortedSeries = out
            }
        } else {
            movieSortRun += 1
            let run = movieSortRun, all = movies
            guard how != .list, !all.isEmpty else { sortedMovies = nil; return }
            Task { [weak self] in
                let out = await Task.detached(priority: .userInitiated) { LibraryOrder.movies(all, how, language: language) }.value
                guard let self, self.movieSortRun == run else { return }
                self.sortedMovies = out
            }
        }
    }

    // MARK: - Tekrar izle

    /// Geçmiş (ya da başlamış) bir programı baştan izlemek için oynatma isteği; desteklenmiyorsa nil.
    func catchup(_ ch: Channel, _ p: EPGProgram) -> PlayRequest? {
        guard let pl = active, pl.kind == .xtream, ch.key.hasPrefix("x"),
              let days = ch.archiveDays, days > 0 else { return nil }
        let now = Date().timeIntervalSince1970
        guard p.start < now - 60, p.start > now - Double(days) * 86400 else { return nil }
        let sid = String(ch.key.dropFirst())
        let tz = account?.timezone.flatMap { TimeZone(identifier: $0) } ?? .current
        let minutes = max(Int(ceil((p.end - p.start) / 60)), 1)
        let url = XtreamAPI(pl).catchupURL(streamId: sid, start: Date(timeIntervalSince1970: p.start),
                                          minutes: minutes, timeZone: tz)
        let item = Channel(id: "cu-\(sid)-\(Int(p.start))", key: "cu:\(sid):\(Int(p.start))", name: p.title,
                           group: ch.name + " · " + loc("Tekrar izle", "Replay"), logo: ch.logo, url: url, epgId: nil)
        return PlayRequest(list: [item], index: 0, isLive: false, startAt: 0, seriesId: nil)
    }

    // MARK: - Kaldığın yer

    func progress(for key: String) -> WatchProgress? { progress[key] }

    /// Oynatıcı birkaç saniyede bir çağırır. %95'i geçince "izlendi" sayılır ve kayıt silinir.
    func saveProgress(_ ch: Channel, position: Double, duration: Double, seriesId: String?) {
        guard duration > 0, position >= 0 else { return }
        let key = ch.key
        if let sid = seriesId {
            lastEpisode[sid] = key
            episodeMarks[sid] = EpisodeMark(ch)
        }
        if position / duration >= 0.95 || duration - position < 60 && duration > 600 {
            progress[key] = nil
        } else if position >= 10 {
            progress[key] = WatchProgress(position: position, duration: duration, updated: Date().timeIntervalSince1970)
        }
        saveState()
    }

    /// İzlemeye devam edilen filmler (en son izlenen önce)
    var continueMovies: [VodItem] {
        movies.filter { progress[$0.key] != nil }
            .sorted { (progress[$0.key]?.updated ?? 0) > (progress[$1.key]?.updated ?? 0) }
    }

    /// İzlemeye devam edilen diziler
    var continueSeries: [SeriesItem] {
        func stamp(_ s: SeriesItem) -> Double {
            guard let ep = lastEpisode[s.id] else { return 0 }
            return progress[ep]?.updated ?? 1
        }
        return series.filter { lastEpisode[$0.id] != nil }.sorted { stamp($0) > stamp($1) }
    }

    /// Yarım kalan film ve diziler, en son izlenen önce (kilitliler hariç)
    var resumeItems: [ResumeItem] {
        var out: [ResumeItem] = []
        if !progress.isEmpty {
            for (key, p) in progress {
                if let i = movieIndex[key], !isLocked(movies[i]) { out.append(ResumeItem(target: .movie(movies[i]), progress: p, backdrop: backdrops["m:" + key])) }
            }
            for (sid, ep) in lastEpisode {
                if let p = progress[ep], let i = seriesIndex[sid], !isLocked(series[i]) {
                    out.append(ResumeItem(target: .series(series[i]), progress: p, mark: episodeMarks[sid], backdrop: backdrops["s:" + sid]))
                }
            }
        }
        return out.sorted { $0.progress.updated > $1.progress.updated }
    }

    // MARK: - Geniş görseller

    func setBackdrop(_ id: String, _ address: String?) {
        guard let address, !address.isEmpty else { noBackdrop.insert(id); return }
        guard backdrops[id] != address else { return }
        if backdrops.count >= 300 { backdrops = backdrops.filter { resumeIds.contains($0.key) } }
        backdrops[id] = address
        saveState()
    }

    private var resumeIds: Set<String> { Set(progress.keys.map { "m:" + $0 } + lastEpisode.keys.map { "s:" + $0 }) }

    /// "Bu bilgi yanlış" denince TMDB'nin görseli de kalkar
    func removeBackdrop(_ id: String) {
        guard backdrops.removeValue(forKey: id) != nil else { return }
        saveState()
    }

    /// Ana sayfadaki büyük kartın görseli: daha önce sayfası açılmamışsa bir kez aranır
    func findBackdrop(_ target: ResumeItem.Target) async {
        let id = target.id
        guard backdrops[id] == nil, !noBackdrop.contains(id), let p = active else { return }
        var details: MediaDetails?
        var info: TmdbInfo?
        switch target {
        case .movie(let m):
            if p.kind == .xtream, let sid = m.streamId { details = try? await XtreamAPI(p).movieInfo(sid) }
            if Tmdb.allowed(id) {
                info = await Tmdb.lookup(tv: false, id: details?.tmdbId, name: m.name, year: m.year ?? details?.year, durationSecs: details?.durationSecs)
            }
        case .series(let s):
            if p.kind == .xtream, let sid = s.seriesId { details = try? await XtreamAPI(p).seriesInfo(sid).details }
            if Tmdb.allowed(id) {
                info = await Tmdb.lookup(tv: true, id: details?.tmdbId, name: s.name, year: s.year ?? details?.year, durationSecs: nil)
            }
        }
        guard !Task.isCancelled, activeId == p.id else { return }
        setBackdrop(id, info?.arka ?? details?.backdrop)
    }

    // Ana sayfadaki favoriler (kilitliler hariç, listedeki sırayla)
    var homeFavoriteMovies: [VodItem] {
        favorites.compactMap { $0.hasPrefix("m:") ? movieIndex[String($0.dropFirst(2))] : nil }.sorted().map { movies[$0] }.filter { !isLocked($0) }
    }

    var homeFavoriteSeries: [SeriesItem] {
        favorites.compactMap { $0.hasPrefix("s:") ? seriesIndex[String($0.dropFirst(2))] : nil }.sorted().map { series[$0] }.filter { !isLocked($0) }
    }

    // MARK: - Kilit

    func isLocked(_ c: Channel) -> Bool {
        locks.contains(LockKey.channel(c)) || locks.contains(LockKey.group(.live, c.group))
    }

    func isLocked(_ m: VodItem) -> Bool {
        locks.contains(LockKey.movie(m)) || locks.contains(LockKey.group(.vod, m.group))
    }

    func isLocked(_ s: SeriesItem) -> Bool {
        locks.contains(LockKey.series(s)) || locks.contains(LockKey.group(.ser, s.group))
    }

    func isGroupLocked(_ kind: LibraryKind, _ g: String) -> Bool {
        locks.contains(LockKey.group(kind, g))
    }

    /// Tek öğenin kendi kilidi (grup kilidi ayrı)
    func hasOwnLock(_ key: String) -> Bool { locks.contains(key) }

    func setLock(_ key: String, _ on: Bool) {
        if on { locks.insert(key) } else { locks.remove(key) }
        saveState()
    }

    /// Önbelleği (kanal/film/dizi kopyası, logolar) temizleyip listeyi yeniden indirir.
    func clearCacheAndReload() {
        for p in playlists { Disk.removeCache(cacheName(p)) }
        URLCache.shared.removeAllCachedResponses()
        reload()
    }

    /// Önbellek boyutu (bayt)
    var cacheSize: Int {
        Disk.cacheSize() + URLCache.shared.currentDiskUsage
    }

    var lockedCount: Int {
        channels.filter { isLocked($0) }.count + movies.filter { isLocked($0) }.count + series.filter { isLocked($0) }.count
    }

    // MARK: - İç işler

    private func apply(_ lib: LibraryData) {
        epgURL = lib.epgURL
        channels = lib.channels
        groups = AppStore.groupOrder(lib.channels.map(\.group))
        movies = lib.movies
        movieGroups = AppStore.groupOrder(lib.movies.map(\.group))
        series = lib.series
        seriesGroups = AppStore.groupOrder(lib.series.map(\.group))
        var map: [String: Channel] = [:]
        map.reserveCapacity(lib.channels.count)
        for ch in lib.channels where map[ch.key] == nil { map[ch.key] = ch }
        byKey = map
        movieIndex = Dictionary(lib.movies.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { a, _ in a })
        seriesIndex = Dictionary(lib.series.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        groupCounts = AppStore.counts(lib.channels.map(\.group))
        movieGroupCounts = AppStore.counts(lib.movies.map(\.group))
        seriesGroupCounts = AppStore.counts(lib.series.map(\.group))
        movieSortOptions = LibraryOrder.options(added: lib.movies.contains { ($0.added ?? 0) > 0 },
                                                rating: lib.movies.contains { ($0.rating ?? 0) > 0 },
                                                year: lib.movies.contains { LibraryOrder.yearOf($0.year) != nil })
        seriesSortOptions = LibraryOrder.options(added: lib.series.contains { ($0.added ?? 0) > 0 },
                                                 rating: lib.series.contains { ($0.rating ?? 0) > 0 },
                                                 year: lib.series.contains { LibraryOrder.yearOf($0.year) != nil })
        resort(.vod)
        resort(.ser)
        feedRun += 1
        let run = feedRun, mv = lib.movies, sr = lib.series
        Task { [weak self] in
            let f = await Task.detached(priority: .userInitiated) { HomeFeed.make(mv, sr) }.value
            guard let self, self.feedRun == run else { return }
            self.feed = f
        }
    }

    private static func counts(_ all: [String]) -> [String: Int] {
        var d: [String: Int] = [:]
        for g in all { d[g, default: 0] += 1 }
        return d
    }

    /// İlk görülme sırası; grupsuzlar ("Diğer") en sona.
    private static func groupOrder(_ all: [String]) -> [String] {
        var seen = Set<String>()
        var order: [String] = []
        for g in all where !seen.contains(g) {
            seen.insert(g)
            order.append(g)
        }
        if let i = order.firstIndex(of: ""), order.count > 1 {
            order.remove(at: i)
            order.append("")
        }
        return order
    }

    private func cacheName(_ p: Playlist) -> String { "library-\(p.id).json" }

    private func restoreState(for p: Playlist) {
        let st = Disk.load(PlaylistState.self, from: "state-\(p.id).json") ?? PlaylistState()
        favorites = Set(st.favorites)
        recents = st.recents
        account = st.account
        progress = st.progress ?? [:]
        lastEpisode = st.lastEpisode ?? [:]
        locks = Set(st.locks ?? [])
        layouts = st.categories ?? [:]
        episodeMarks = st.episodeMarks ?? [:]
        backdrops = st.backdrops ?? [:]
        noBackdrop = []
    }

    private func saveState() {
        guard let id = activeId else { return }
        let st = PlaylistState(favorites: Array(favorites), recents: recents, account: account,
                               progress: progress, lastEpisode: lastEpisode, locks: Array(locks),
                               categories: layouts.isEmpty ? nil : layouts, episodeMarks: episodeMarks.isEmpty ? nil : episodeMarks,
                               backdrops: backdrops.isEmpty ? nil : backdrops)
        Disk.save(st, to: "state-\(id).json")
    }
}

struct HiddenCategory: Equatable {
    let kind: LibraryKind
    let name: String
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

    /// Dosyadan eklenen listelerin kopyası (ham)
    static func data(_ name: String) -> Data? {
        try? Data(contentsOf: supportDir.appendingPathComponent(name))
    }

    static func saveData(_ data: Data, to name: String) throws {
        try data.write(to: supportDir.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func cacheSize() -> Int {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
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
