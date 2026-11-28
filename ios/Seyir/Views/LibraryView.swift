import SwiftUI

enum LibraryFilter: Hashable {
    case all
    case favorites
    case continueWatching
    case locked
    case group(String)
}

/// Filmler ya da diziler: afiş ızgarası, gruplar, arama, izlemeye devam, kilitli.
@MainActor
struct LibraryView: View {
    let kind: LibraryKind   // .vod ya da .ser

    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var lock: LockManager
    @Environment(\.theme) private var theme

    @State private var filter: LibraryFilter = .all
    @State private var query = ""
    @State private var path = NavigationPath()
    @State private var pinRequest: PinRequest?
    @State private var showLockedSection = false

    private var isMovies: Bool { kind == .vod }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                theme.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    chips
                    LockOpenBadge()
                    content
                }
            }
            .navigationTitle(isMovies ? loc("Filmler", "Movies") : loc("Diziler", "Series"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: isMovies ? loc("Film ara", "Search movies") : loc("Dizi ara", "Search series"))
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if store.loading {
                        ProgressView()
                    } else {
                        Button { store.reload() } label: { Image(systemName: "arrow.clockwise") }
                            .accessibilityLabel(loc("Yenile", "Refresh"))
                    }
                }
            }
            .navigationDestination(for: VodItem.self) { m in
                MovieDetailView(movie: m)
            }
            .navigationDestination(for: SeriesItem.self) { s in
                SeriesDetailView(series: s)
            }
            .themedBars(theme)
        }
        .pinSheet($pinRequest, lock: lock, theme: theme)
        .onChange(of: store.activeId) { _ in
            filter = .all
            query = ""
            path = NavigationPath()
        }
        .onChange(of: lock.sessionUnlocked) { _ in closeLockedIfNeeded() }
        .onChange(of: lock.unlockedUntil) { _ in closeLockedIfNeeded() }
    }

    // MARK: - Çipler

    private var groups: [String] { isMovies ? store.movieGroups : store.seriesGroups }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(.all, loc("Tümü", "All"), icon: "square.grid.2x2",
                     count: isMovies ? store.movies.count : store.series.count)
                chip(.favorites, loc("Favoriler", "Favorites"), icon: "star.fill",
                     count: isMovies ? store.favoriteMovies.count : store.favoriteSeries.count)
                chip(.continueWatching, loc("İzlemeye devam", "Continue watching"), icon: "play.circle",
                     count: isMovies ? store.continueMovies.count : store.continueSeries.count)
                chip(.locked, loc("Kilitli", "Locked"), icon: "lock.fill", count: nil)
                ForEach(visibleGroups, id: \.self) { g in
                    chip(.group(g), Channel.groupTitle(g), icon: store.isGroupLocked(kind, g) ? "lock.fill" : nil,
                         count: (isMovies ? store.movieGroupCounts : store.seriesGroupCounts)[g])
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 48)
            .padding(.vertical, 10)
        }
        .overlay(alignment: .trailing) {
            ZStack(alignment: .trailing) {
                LinearGradient(colors: [theme.bgTop.opacity(0), theme.bgTop], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 56)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.textDim)
                    .padding(.trailing, 8)
            }
            .allowsHitTesting(false)
        }
    }

    /// "Kilitli içeriği gizle" açıksa kilitli gruplar çip satırında görünmez.
    private var visibleGroups: [String] {
        lock.hideLocked ? groups.filter { !store.isGroupLocked(kind, $0) } : groups
    }

    private func chip(_ f: LibraryFilter, _ title: String, icon: String?, count: Int?) -> some View {
        let selected = filter == f
        return Button {
            select(f)
        } label: {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.caption.weight(.semibold)) }
                Text(title)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                if let n = count, n > 0 {
                    Text(formatCount(n))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .opacity(0.7)
                }
            }
            .foregroundStyle(selected ? Color.white : theme.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                if selected {
                    Capsule().fill(theme.accentGradient)
                } else {
                    Capsule().fill(theme.surface)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func select(_ f: LibraryFilter) {
        let needsPin: Bool
        switch f {
        case .locked: needsPin = true
        case .group(let g): needsPin = store.isGroupLocked(kind, g)
        default: needsPin = false
        }
        if needsPin && !lock.isUnlocked {
            pinRequest = PinRequest(title: loc("Kilitli içerik", "Locked content")) {
                filter = f
                showLockedSection = true
            }
        } else {
            filter = f
            if needsPin { showLockedSection = true }
        }
    }

    /// Kilit kendiliğinden kapanınca kilitli bölümden çık.
    private func closeLockedIfNeeded() {
        guard showLockedSection, !lock.isUnlocked, lock.ask != .every else { return }
        showLockedSection = false
        filter = .all
    }

    // MARK: - İçerik

    private var movieList: [VodItem] {
        var base: [VodItem]
        switch filter {
        case .all: base = store.movies
        case .favorites: base = store.favoriteMovies
        case .continueWatching: base = store.continueMovies
        case .locked: base = store.movies.filter { store.isLocked($0) }
        case .group(let g): base = store.movies.filter { $0.group == g }
        }
        if lock.hideLocked && filter != .locked {
            if case .group(let g) = filter, store.isGroupLocked(.vod, g) {} else {
                base = base.filter { !store.isLocked($0) }
            }
        }
        let q = query.trimmed.searchKey
        if !q.isEmpty { base = base.filter { $0.sk.contains(q) } }
        return base
    }

    private var seriesList: [SeriesItem] {
        var base: [SeriesItem]
        switch filter {
        case .all: base = store.series
        case .favorites: base = store.favoriteSeries
        case .continueWatching: base = store.continueSeries
        case .locked: base = store.series.filter { store.isLocked($0) }
        case .group(let g): base = store.series.filter { $0.group == g }
        }
        if lock.hideLocked && filter != .locked {
            if case .group(let g) = filter, store.isGroupLocked(.ser, g) {} else {
                base = base.filter { !store.isLocked($0) }
            }
        }
        let q = query.trimmed.searchKey
        if !q.isEmpty { base = base.filter { $0.sk.contains(q) } }
        return base
    }

    @Environment(\.horizontalSizeClass) private var hSize

    /// iPad'de (geniş ekran) daha büyük afişler
    private var columns: [GridItem] {
        hSize == .regular
            ? [GridItem(.adaptive(minimum: 160, maximum: 220), spacing: 18, alignment: .top)]
            : [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 12, alignment: .top)]
    }

    @ViewBuilder
    private var content: some View {
        let total = isMovies ? store.movies.count : store.series.count
        if total == 0 {
            if store.loading {
                emptyState(nil, loc("Yükleniyor…", "Loading…"), nil)
            } else {
                emptyState(isMovies ? "film" : "tv",
                           isMovies ? loc("Bu listede film yok", "No movies in this list") : loc("Bu listede dizi yok", "No series in this list"),
                           loc("Listende film ya da dizi varsa burada görünür.", "If your list has movies or series, they appear here."))
            }
        } else if isMovies {
            let items = movieList
            if items.isEmpty {
                filteredEmpty
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(items) { m in
                            let locked = store.isLocked(m)
                            PosterCard(title: m.name, url: m.posterURL, locked: locked,
                                       progress: store.progress(for: m.key)?.fraction, badge: nil,
                                       favorite: store.isFavorite(movie: m))
                                .onTapGesture { open(m, locked: locked) }
                        }
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.immediately)
            }
        } else {
            let items = seriesList
            if items.isEmpty {
                filteredEmpty
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(items) { s in
                            let locked = store.isLocked(s)
                            PosterCard(title: s.name, url: s.posterURL, locked: locked, progress: nil,
                                       badge: s.episodes.map { loc("\($0.count) bölüm", "\($0.count) ep.") },
                                       favorite: store.isFavorite(series: s))
                                .onTapGesture { open(s, locked: locked) }
                        }
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
    }

    @ViewBuilder
    private var filteredEmpty: some View {
        if !query.trimmed.isEmpty {
            emptyState("magnifyingglass", loc("Sonuç bulunamadı", "No results"), nil)
        } else if filter == .favorites {
            emptyState("star", loc("Henüz favori yok", "No favorites yet"),
                       loc("Detay sayfasındaki yıldıza bas.", "Tap the star on the detail page."))
        } else if filter == .continueWatching {
            emptyState("play.circle", loc("Yarım kalan yok", "Nothing in progress"),
                       loc("İzlemeye başladıkların burada görünür.", "What you start watching appears here."))
        } else if filter == .locked {
            emptyState("lock", loc("Kilitli içerik yok", "No locked content"),
                       loc("Detay sayfasındaki kilit düğmesiyle kilitleyebilirsin.", "Use the lock button on the detail page."))
        } else {
            emptyState(isMovies ? "film" : "tv", loc("Burada bir şey yok", "Nothing here"), nil)
        }
    }

    private func emptyState(_ icon: String?, _ title: String, _ detail: String?) -> some View {
        VStack(spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(theme.accent)
            } else {
                ProgressView().controlSize(.large)
            }
            Text(title).font(.headline).foregroundStyle(theme.text)
            if let detail {
                Text(detail).font(.subheadline).foregroundStyle(theme.textDim).multilineTextAlignment(.center)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func open(_ m: VodItem, locked: Bool) {
        if locked && !lock.isUnlocked {
            pinRequest = PinRequest(title: loc("Kilitli film", "Locked movie")) { path.append(m) }
        } else {
            path.append(m)
        }
    }

    private func open(_ s: SeriesItem, locked: Bool) {
        if locked && !lock.isUnlocked {
            pinRequest = PinRequest(title: loc("Kilitli dizi", "Locked series")) { path.append(s) }
        } else {
            path.append(s)
        }
    }
}

// MARK: - Afiş kartı

struct PosterCard: View {
    @Environment(\.theme) private var theme
    let title: String
    let url: URL?
    let locked: Bool
    let progress: Double?
    let badge: String?
    var favorite: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.surface2)
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .overlay {
                        if locked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(theme.textDim)
                        } else if let url {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let img):
                                    img.resizable().scaledToFill()
                                default:
                                    placeholder
                                }
                            }
                        } else {
                            placeholder
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                if let p = progress, p > 0 {
                    GeometryReader { g in
                        VStack {
                            Spacer()
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.black.opacity(0.5))
                                Rectangle().fill(theme.accent).frame(width: g.size.width * p)
                            }
                            .frame(height: 4)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if favorite && !locked {
                    VStack {
                        HStack {
                            Spacer()
                            Image(systemName: "star.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color.yellow)
                                .padding(5)
                                .background(Color.black.opacity(0.55), in: Circle())
                                .padding(6)
                        }
                        Spacer()
                    }
                }

                if let badge {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.6), in: Capsule())
                        .padding(6)
                }
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.text)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    private var placeholder: some View {
        VStack(spacing: 6) {
            Image(systemName: "film")
                .font(.title2)
                .foregroundStyle(theme.textDim.opacity(0.7))
            Text(title)
                .font(.caption2)
                .foregroundStyle(theme.textDim)
                .lineLimit(3)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)
        }
    }
}

/// "Kilit açık · 12 dk" etiketi; basınca hemen kilitlenir.
struct LockOpenBadge: View {
    @EnvironmentObject private var lock: LockManager
    @Environment(\.theme) private var theme
    @State private var now = Date()
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if let label = lock.openLabel {
                Button {
                    lock.lockNow()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.open.fill")
                        Text(label)
                        Text("· " + loc("Kilitle", "Lock")).fontWeight(.bold)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.orange)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.orange.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 6)
                .id(now)
            }
        }
        .onReceive(timer) { now = $0 }
    }
}
