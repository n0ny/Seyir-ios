import SwiftUI

/// Ana sayfa: kaldığın yer, favoriler ve yeni eklenenler. Kilitli içerik burada hiç görünmez.
@MainActor
struct HomeView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var lock: LockManager
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var epg: EPGStore
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var hSize

    @State private var path = NavigationPath()
    @State private var playing: PlayRequest?

    private struct SeriesResume: Hashable { let series: SeriesItem }

    private var pad: Bool { hSize == .regular }
    private var side: CGFloat { pad ? 24 : 16 }
    private var posterWidth: CGFloat { pad ? 150 : 116 }

    var body: some View {
        // Tek seferde hesapla: aynı listeler sayfanın birkaç yerinde kullanılıyor
        let resume = store.resumeItems
        let hiddenV = store.hiddenGroups(.vod), hiddenS = store.hiddenGroups(.ser), hiddenC = store.hiddenGroups(.live)
        let newFilms = Array(store.feed.newMovies.lazy.filter { !store.isLocked($0) && !hiddenV.contains($0.group) }.prefix(20))
        let picks = Array(store.feed.picks.lazy.filter { !store.isLocked($0) && !hiddenV.contains($0.group) }.prefix(20))
        let newSeries = Array(store.feed.newSeries.lazy.filter { !store.isLocked($0) && !hiddenS.contains($0.group) }.prefix(20))
        let favChannels = store.favoriteChannels.filter { !store.isLocked($0) }
        let recents = Array(store.recentChannels.lazy.filter { !store.isLocked($0) }.prefix(15))
        let favSeries = Array(store.homeFavoriteSeries.prefix(30))
        let favFilms = Array(store.homeFavoriteMovies.prefix(30))
        let some = favChannels.isEmpty && recents.isEmpty
            ? Array(store.channels.lazy.filter { !store.isLocked($0) && !hiddenC.contains($0.group) }.prefix(15)) : []
        let heroFilm = resume.isEmpty ? (newFilms.isEmpty ? picks : newFilms).first { $0.posterURL != nil } : nil

        return NavigationStack(path: $path) {
            ZStack {
                theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header
                        if let r = resume.first {
                            HeroCard(label: loc("Kaldığın yerden", "Pick up where you left off"), title: r.title, sub: r.subtitle,
                                     progress: r.progress.fraction, button: loc("Devam et", "Continue"), wide: r.wide, poster: r.poster, height: pad ? 280 : 236) { open(r) }
                                .padding(.horizontal, side)
                        } else if let m = heroFilm {
                            HeroCard(label: newFilms.isEmpty ? loc("Öne çıkan", "Featured") : loc("Yeni eklendi", "Just added"), title: m.name, sub: info(m),
                                     progress: nil, button: loc("İzle", "Watch"), wide: store.backdrops["m:" + m.key].flatMap { URL(string: $0) }, poster: m.posterURL, height: pad ? 280 : 236) { path.append(m) }
                                .padding(.horizontal, side)
                        }
                        if !some.isEmpty { channelRow(loc("Kanallar", "Channels"), some, all: .all) }
                        if !recents.isEmpty && favChannels.isEmpty {
                            channelRow(loc("Son izlediğin kanallar", "Recently watched channels"), recents, all: .recents)
                        }
                        if !favChannels.isEmpty {
                            channelRow(loc("Favori kanalların", "Your favorite channels"), Array(favChannels.prefix(40)), all: .favorites)
                        }
                        if resume.count > 1 { resumeRow(Array(resume.dropFirst().prefix(20))) }
                        if !newFilms.isEmpty {
                            filmRow(loc("Yeni eklenen filmler", "New movies"), newFilms, all: .newest)
                        } else if !picks.isEmpty {
                            filmRow(loc("Filmler", "Movies"), picks, all: .all)
                        }
                        if !favSeries.isEmpty { seriesRow(loc("Favori dizilerin", "Your favorite series"), favSeries, all: .favorites) }
                        if !newSeries.isEmpty { seriesRow(loc("Yeni eklenen diziler", "New series"), newSeries, all: .newest) }
                        if !favFilms.isEmpty { filmRow(loc("Favori filmlerin", "Your favorite movies"), favFilms, all: .favorites) }
                        if !recents.isEmpty && !favChannels.isEmpty {
                            channelRow(loc("Son izlediğin kanallar", "Recently watched channels"), recents, all: .recents)
                        }
                        if store.channels.isEmpty && store.movies.isEmpty && store.series.isEmpty { emptyNote }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .refreshable { store.reload() }
                .statusBarCover(theme.bgTop)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: VodItem.self) { m in MovieDetailView(movie: m) }
            .navigationDestination(for: SeriesItem.self) { s in SeriesDetailView(series: s) }
            .navigationDestination(for: SeriesResume.self) { r in SeriesDetailView(series: r.series, autoPlay: true) }
            .themedBars(theme)
        }
        .fullScreenCover(item: $playing) { req in
            PlayerScreen(request: req)
                .environmentObject(store)
                .environmentObject(lock)
                .environmentObject(pro)
                .environmentObject(epg)
                .environment(\.theme, theme)
        }
        .onChange(of: store.activeId) { _ in path = NavigationPath() }
        // Büyük kartın geniş görseli
        .task(id: resume.first?.id ?? heroFilm.map { "m:" + $0.key }) {
            if let r = resume.first {
                await store.findBackdrop(r.target)
            } else if let m = heroFilm {
                await store.findBackdrop(.movie(m))
            }
        }
    }

    // MARK: - Üst satır

    private var header: some View {
        HStack(spacing: 10) {
            EyeLogo(size: 36)
            Text("Seyir IPTV")
                .font(.system(size: 23, weight: .heavy, design: .rounded))
                .foregroundStyle(theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            if store.loading { ProgressView() }
            Button { settings.settingsOpen = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(theme.text)
                    .frame(width: 42, height: 42)
                    .background(theme.surface, in: Circle())
                    .overlay(Circle().stroke(theme.border, lineWidth: 1))
            }
            .accessibilityLabel(loc("Ayarlar", "Settings"))
        }
        .padding(.horizontal, side)
    }

    private var emptyNote: some View {
        Text(store.loadError ?? (store.loading ? loc("Liste yükleniyor…", "Loading the list…")
                                               : loc("Bu listede kanal yok. Aşağı çekip yenilemeyi dene.", "This list has no channels. Pull down to refresh.")))
            .font(.subheadline)
            .foregroundStyle(theme.textDim)
            .padding(.horizontal, side)
            .padding(.top, 20)
    }

    // MARK: - Satırlar

    private func row<C: View>(_ title: String, all: @escaping () -> Void, @ViewBuilder _ cards: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.title3.weight(.bold)).foregroundStyle(theme.text).lineLimit(1)
                Spacer(minLength: 8)
                Button(action: all) {
                    HStack(spacing: 2) {
                        Text(loc("Tümü", "All"))
                        Image(systemName: "chevron.right").font(.caption.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accent)
                }
            }
            .padding(.horizontal, side)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) { cards() }
                    .padding(.horizontal, side)
            }
        }
    }

    private func channelRow(_ title: String, _ list: [Channel], all: ChannelFilter) -> some View {
        row(title, all: { settings.liveRequest = all; settings.tab = 0 }) {
            ForEach(list) { ch in
                VStack(alignment: .leading, spacing: 3) {
                    ChannelLogo(channel: ch, size: 84)
                        .overlay(RoundedRectangle(cornerRadius: 84 * 0.22, style: .continuous).stroke(theme.border, lineWidth: 1))
                        .padding(.bottom, 3)
                    Text(ch.name).font(.footnote.weight(.bold)).foregroundStyle(theme.text).lineLimit(1)
                    Text(epg.current(for: ch)?.title ?? ch.groupTitle).font(.caption2).foregroundStyle(theme.textDim).lineLimit(1)
                }
                .frame(width: 84)
                .contentShape(Rectangle())
                .onTapGesture {
                    playing = PlayRequest(list: list, index: list.firstIndex { $0.id == ch.id } ?? 0)
                }
            }
        }
    }

    private func filmRow(_ title: String, _ list: [VodItem], all: LibraryFilter) -> some View {
        row(title, all: { settings.movieRequest = all; settings.tab = 1 }) {
            ForEach(list) { m in
                PosterCard(title: m.name, url: m.posterURL, locked: false, progress: store.progress(for: m.key)?.fraction, badge: nil)
                    .frame(width: posterWidth)
                    .onTapGesture { path.append(m) }
            }
        }
    }

    private func seriesRow(_ title: String, _ list: [SeriesItem], all: LibraryFilter) -> some View {
        row(title, all: { settings.seriesRequest = all; settings.tab = 2 }) {
            ForEach(list) { s in
                PosterCard(title: s.name, url: s.posterURL, locked: false, progress: nil, badge: nil)
                    .frame(width: posterWidth)
                    .onTapGesture { path.append(s) }
            }
        }
    }

    private func resumeRow(_ list: [ResumeItem]) -> some View {
        row(loc("Yarım kalanlar", "Continue watching"), all: {
            let episodes = list.filter { if case .series = $0.target { return true } else { return false } }.count
            if episodes * 2 > list.count {
                settings.seriesRequest = .continueWatching; settings.tab = 2
            } else {
                settings.movieRequest = .continueWatching; settings.tab = 1
            }
        }) {
            ForEach(list) { r in
                ZStack(alignment: .bottomLeading) {
                    HomeImage(url: r.wide ?? r.poster)
                    LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: UnitPoint(x: 0.5, y: 0.25), endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).font(.subheadline.weight(.heavy)).foregroundStyle(.white).lineLimit(1)
                        Text(r.subtitle).font(.caption2).foregroundStyle(Color(hex: 0xDFE2EA)).lineLimit(1)
                    }
                    .padding(.horizontal, 11)
                    .padding(.bottom, 12)
                    ThinProgress(value: r.progress.fraction, tint: theme.accent, track: .white.opacity(0.33), height: 4)
                }
                .frame(width: pad ? 250 : 204, height: pad ? 148 : 120)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture { open(r) }
            }
        }
    }

    // MARK: - Açma

    private func info(_ m: VodItem) -> String {
        [LibraryOrder.yearOf(m.year).map(String.init), m.rating.flatMap { $0 > 0 ? String(format: "★ %.1f", $0) : nil }].compactMap { $0 }.joined(separator: "  ·  ")
    }

    private func open(_ r: ResumeItem) {
        switch r.target {
        case .movie(let m):
            let ch = Channel(id: m.key, key: m.key, name: m.name, group: m.year ?? m.group, logo: m.poster, url: m.url, epgId: nil)
            playing = PlayRequest(list: [ch], index: 0, isLive: false, startAt: r.progress.position, seriesId: nil)
        case .series(let s):
            // Bölüm listesi elimizdeyse doğrudan, değilse dizinin sayfası üzerinden açılır
            if let lp = LastPlay.load(), lp.playlistId == store.activeId, lp.seriesId == s.id, lp.current?.key == store.lastEpisode[s.id] {
                playing = PlayRequest(list: lp.list, index: lp.index, isLive: false, startAt: r.progress.position, seriesId: s.id)
            } else {
                path.append(SeriesResume(series: s))
            }
        }
    }
}

/// Kutuyu dolduran görsel; gelmezse düz zemin
struct HomeImage: View {
    let url: URL?
    @Environment(\.theme) private var theme

    var body: some View {
        // Görselin kendi ölçüsü kutuyu büyütmesin
        theme.surface2.overlay {
            if let url {
                RemoteImage(url: url, pixels: 1000) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
            }
        }
        .clipped()
        // Kırpılan görselin görünmeyen kısmı üstündeki ve altındaki düğmelere basmayı engellemesin
        .allowsHitTesting(false)
    }
}

/// Sayfanın başındaki büyük kart
private struct HeroCard: View {
    let label: String
    let title: String
    let sub: String
    let progress: Double?
    let button: String
    let wide: URL?
    let poster: URL?
    let height: CGFloat
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                Color(hex: 0x10131B)
                if let wide {
                    HomeImage(url: wide)
                } else if let poster {
                    // Geniş görsel yok: afiş arkada bulanık, sağda net durur
                    HomeImage(url: poster).blur(radius: 24, opaque: true).overlay(Color(hex: 0x080A10, alpha: 0.45))
                }
                LinearGradient(colors: [Color(hex: 0x080A10, alpha: 0.08), Color(hex: 0x080A10, alpha: 0.9)], startPoint: UnitPoint(x: 0.5, y: 0.1), endPoint: .bottom)
                HStack(alignment: .bottom, spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Color(hex: 0xFFD9C7)).lineLimit(1)
                        Text(title).font(.system(size: 25, weight: .heavy)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                            .minimumScaleFactor(0.8)
                        if !sub.isEmpty { Text(sub).font(.footnote).foregroundStyle(Color(hex: 0xDFE2EA)).lineLimit(1).minimumScaleFactor(0.8) }
                        if let progress {
                            ThinProgress(value: progress, tint: theme.accent, track: .white.opacity(0.33), height: 4).frame(maxWidth: 320).padding(.top, 3)
                        }
                        HStack(spacing: 7) {
                            Image(systemName: "play.fill")
                            Text(button)
                        }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(theme.onAccent)
                        .padding(.leading, 14)
                        .padding(.trailing, 18)
                        .padding(.vertical, 10)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.top, 7)
                    }
                    Spacer(minLength: 0)
                    if wide == nil, poster != nil {
                        HomeImage(url: poster)
                            .frame(width: (height - 32) * 0.82 * 2 / 3, height: (height - 32) * 0.82)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
            }
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(HeroPress())
    }
}

private struct HeroPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.85 : 1).scaleEffect(configuration.isPressed ? 0.99 : 1)
    }
}
