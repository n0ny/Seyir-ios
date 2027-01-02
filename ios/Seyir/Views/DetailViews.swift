import SwiftUI

// MARK: - Ortak parçalar

/// Detay sayfalarının üst kısmı: arka plan, afiş, başlık, bilgiler.
struct DetailHeader: View {
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var hSize
    let title: String
    var original: String?
    let poster: URL?
    let backdrop: URL?
    let meta: [String]
    let rating: Double?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let url = backdrop ?? poster {
                    RemoteImage(url: url, pixels: backdrop == nil ? 400 : 1280) { img in
                        // Geniş görselin üstü kalsın, taşan kısım alttan kesilsin
                        Color.clear.overlay(alignment: backdrop == nil ? .center : .top) { img.resizable().scaledToFill() }
                    } placeholder: { theme.surface2 }
                } else {
                    theme.surface2
                }
            }
            .frame(height: hSize == .regular ? 380 : 230)
            .frame(maxWidth: .infinity)
            .clipped()
            .blur(radius: backdrop == nil ? 18 : 0, opaque: true)
            .clipped()
            .overlay(
                LinearGradient(colors: [.clear, theme.bgTop.opacity(0.7), theme.bgTop],
                               startPoint: .top, endPoint: .bottom)
            )

            HStack(alignment: .bottom, spacing: 14) {
                Group {
                    if let poster {
                        RemoteImage(url: poster, pixels: 700) { $0.resizable().scaledToFill() } placeholder: { theme.surface }
                    } else {
                        theme.surface.overlay(Image(systemName: "film").foregroundStyle(theme.textDim))
                    }
                }
                .frame(width: hSize == .regular ? 150 : 96, height: hSize == .regular ? 225 : 144)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 10, y: 4)

                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(theme.text)
                        .lineLimit(3)
                    if let original {
                        Text(original)
                            .font(.footnote)
                            .foregroundStyle(theme.textDim)
                            .lineLimit(1)
                    }
                    if !meta.isEmpty {
                        Text(meta.joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(theme.textDim)
                            .lineLimit(2)
                    }
                    if let r = rating, r > 0 {
                        Label(String(format: "%.1f", r), systemImage: "star.fill")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(theme.star)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .offset(y: 40)
        }
        .padding(.bottom, 40)
    }
}

/// Özet, yönetmen, oyuncular.
struct DetailInfo: View {
    @Environment(\.theme) private var theme
    let details: MediaDetails?
    let fallbackPlot: String?
    var tmdb: TmdbInfo?
    var series = false

    private var plot: String? {
        if let o = tmdb?.ozet, !o.trimmed.isEmpty { return o }
        return details?.plot ?? fallbackPlot
    }
    private var directors: String? {
        if let y = tmdb?.yonetmen, !y.isEmpty { return y.joined(separator: ", ") }
        return details?.director
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let plot, !plot.isEmpty {
                Text(plot)
                    .font(.subheadline)
                    .foregroundStyle(theme.text.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let d = directors {
                infoLine(series && tmdb?.yonetmen?.isEmpty == false ? loc("Yaratıcı", "Created by") : loc("Yönetmen", "Director"), d)
            }
            if let c = tmdb?.oyuncular, !c.isEmpty {
                CastRow(cast: c)
                    .padding(.top, 4)
            } else if let c = details?.cast {
                infoLine(loc("Oyuncular", "Cast"), c)
            }
        }
    }

    private func infoLine(_ title: String, _ value: String) -> some View {
        (Text(title + ": ").fontWeight(.semibold).foregroundColor(theme.text)
         + Text(value).foregroundColor(theme.textDim))
            .font(.footnote)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Kilit düğmesi (kilitlemek serbest, kaldırmak şifre ister; şifre yoksa önce belirlenir).
struct LockToggleButton: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var lock: LockManager
    @Environment(\.theme) private var theme
    let lockKey: String
    let groupLocked: Bool
    @Binding var pinRequest: PinRequest?

    var body: some View {
        let own = store.hasOwnLock(lockKey)
        Button {
            toggle(own)
        } label: {
            Image(systemName: own || groupLocked ? "lock.fill" : "lock.open")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(own || groupLocked ? Color.orange : theme.text)
                .frame(width: 52, height: 52)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(own ? loc("Kilidi kaldır", "Remove lock") : loc("Kilitle", "Lock"))
    }

    private func toggle(_ own: Bool) {
        if own {
            if lock.isUnlocked {
                store.setLock(lockKey, false)
            } else {
                pinRequest = PinRequest(title: loc("Kilidi kaldırmak için şifre", "PIN to remove the lock")) {
                    store.setLock(lockKey, false)
                }
            }
        } else if !lock.hasPin {
            pinRequest = PinRequest(title: "") { store.setLock(lockKey, true) }
        } else {
            store.setLock(lockKey, true)
        }
    }
}

/// Favori (yıldız) düğmesi
struct FavoriteButton: View {
    @Environment(\.theme) private var theme
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: on ? "star.fill" : "star")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(on ? theme.star : theme.text)
                .frame(width: 52, height: 52)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? loc("Favorilerden çıkar", "Remove from favorites") : loc("Favorilere ekle", "Add to favorites"))
    }
}

// MARK: - Film

@MainActor
struct MovieDetailView: View {
    let movie: VodItem

    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var lock: LockManager
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var epg: EPGStore
    @Environment(\.theme) private var theme

    @State private var details: MediaDetails?
    /// Yalnız kesin eşleşmede gelir; yoksa her şey sağlayıcının bilgisiyle kalır
    @State private var tmdb: TmdbInfo?
    @State private var playing: PlayRequest?
    @State private var pinRequest: PinRequest?

    private var itemId: String { "m:" + movie.key }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DetailHeader(title: tmdb?.title ?? movie.name,
                             original: tmdb?.originalTitle(for: tmdb?.title ?? movie.name),
                             poster: movie.posterURL ?? (details?.poster ?? tmdb?.afis).flatMap { URL(string: $0) },
                             backdrop: (tmdb?.arka ?? details?.backdrop).flatMap { URL(string: $0) },
                             meta: meta,
                             rating: tmdb?.puan ?? details?.rating ?? movie.rating)

                VStack(alignment: .leading, spacing: 18) {
                    VStack(spacing: 10) {
                        buttons
                        if let u = tmdb?.trailerURL { TrailerButton(url: u) }
                    }
                    if store.isGroupLocked(.vod, movie.group) {
                        Label(loc("Bu filmin grubu kilitli.", "This movie's group is locked."), systemImage: "lock.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.orange)
                    }
                    DetailInfo(details: details, fallbackPlot: nil, tmdb: tmdb)
                    if let t = tmdb {
                        TmdbNote(how: t.eslesme) { markWrong() }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadDetails()
            await enrich()
        }
        .fullScreenCover(item: $playing) { req in
            PlayerScreen(request: req)
                .environmentObject(store)
                .environmentObject(lock)
                .environmentObject(pro)
                .environmentObject(epg)
                .environment(\.theme, theme)
        }
        .pinSheet($pinRequest, lock: lock, theme: theme)
    }

    private var meta: [String] {
        var m: [String] = []
        if let y = tmdb?.year ?? details?.year { m.append(y) }
        if let s = tmdb?.sure, s > 0 { m.append(formatDuration(Double(s) * 60)) } else if let d = details?.durationSecs, d > 0 { m.append(formatDuration(d)) }
        if let g = tmdb?.genres ?? details?.genre { m.append(g) }
        if m.isEmpty, !movie.group.isEmpty { m.append(movie.group) }
        return m
    }

    private var buttons: some View {
        let prog = store.progress(for: movie.key)
        return HStack(spacing: 10) {
            Button {
                play(from: prog?.position ?? 0)
            } label: {
                Label(prog != nil ? loc("Devam et · \(formatTime(prog!.position))", "Resume · \(formatTime(prog!.position))")
                                  : loc("İzle", "Play"),
                      systemImage: "play.fill")
            }
            .buttonStyle(PrimaryButtonStyle())

            if prog != nil {
                Button {
                    play(from: 0)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(theme.text)
                        .frame(width: 52, height: 52)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(loc("Baştan başla", "Start over"))
            }

            FavoriteButton(on: store.isFavorite(movie: movie)) { store.toggleFavorite(movie: movie) }

            LockToggleButton(lockKey: LockKey.movie(movie),
                             groupLocked: store.isGroupLocked(.vod, movie.group),
                             pinRequest: $pinRequest)
        }
    }

    private func play(from start: Double) {
        let ch = Channel(id: movie.key, key: movie.key, name: movie.name,
                         group: details?.year ?? movie.group, logo: movie.poster, url: movie.url, epgId: nil)
        playing = PlayRequest(list: [ch], index: 0, isLive: false, startAt: start, seriesId: nil)
    }

    private func loadDetails() async {
        guard details == nil, let p = store.active, p.kind == .xtream, let sid = movie.streamId else { return }
        details = try? await XtreamAPI(p).movieInfo(sid)
    }

    private func enrich() async {
        guard tmdb == nil else { return }
        var info: TmdbInfo?
        if Tmdb.allowed(itemId) {
            info = await Tmdb.lookup(tv: false, id: details?.tmdbId, name: movie.name, year: movie.year ?? details?.year,
                                     durationSecs: details?.durationSecs)
        }
        guard !Task.isCancelled else { return }
        if let info { withAnimation(.easeOut(duration: 0.25)) { tmdb = info } }
        store.setBackdrop(itemId, info?.arka ?? details?.backdrop)
    }

    private func markWrong() {
        Tmdb.markWrong(itemId)
        store.removeBackdrop(itemId)
        withAnimation(.easeOut(duration: 0.25)) { tmdb = nil }
        store.setBackdrop(itemId, details?.backdrop)
    }
}

// MARK: - Dizi

@MainActor
struct SeriesDetailView: View {
    let series: SeriesItem
    /// Ana sayfadan "Devam et" ile gelindi: bölümler yüklenince kaldığı bölüm açılır
    @State var autoPlay = false

    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var lock: LockManager
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var epg: EPGStore
    @Environment(\.theme) private var theme

    @State private var details: MediaDetails?
    /// Yalnız kesin eşleşmede gelir; yoksa her şey sağlayıcının bilgisiyle kalır
    @State private var tmdb: TmdbInfo?
    @State private var episodes: [Episode] = []
    @State private var loading = false
    @State private var error: String?
    @State private var season: Int = 1
    @State private var playing: PlayRequest?
    @State private var pinRequest: PinRequest?

    private var seasons: [Int] { Array(Set(episodes.map(\.season))).sorted() }
    private var itemId: String { "s:" + series.id }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DetailHeader(title: tmdb?.title ?? series.name,
                             original: tmdb?.originalTitle(for: tmdb?.title ?? series.name),
                             poster: series.posterURL ?? (details?.poster ?? tmdb?.afis).flatMap { URL(string: $0) },
                             backdrop: (tmdb?.arka ?? details?.backdrop).flatMap { URL(string: $0) },
                             meta: meta,
                             rating: tmdb?.puan ?? details?.rating ?? series.rating)

                VStack(alignment: .leading, spacing: 18) {
                    VStack(spacing: 10) {
                        buttons
                        if let u = tmdb?.trailerURL { TrailerButton(url: u) }
                    }
                    if store.isGroupLocked(.ser, series.group) {
                        Label(loc("Bu dizinin grubu kilitli.", "This series' group is locked."), systemImage: "lock.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.orange)
                    }
                    DetailInfo(details: details, fallbackPlot: series.plot, tmdb: tmdb, series: true)
                    if let t = tmdb {
                        TmdbNote(how: t.eslesme) { markWrong() }
                    }

                    if loading && episodes.isEmpty {
                        HStack { Spacer(); ProgressView(); Spacer() }.padding(.vertical, 20)
                    } else if let error, episodes.isEmpty {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.orange)
                    } else if !episodes.isEmpty {
                        seasonPicker
                        episodeList
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
            await enrich()
        }
        .fullScreenCover(item: $playing) { req in
            PlayerScreen(request: req)
                .environmentObject(store)
                .environmentObject(lock)
                .environmentObject(pro)
                .environmentObject(epg)
                .environment(\.theme, theme)
        }
        .pinSheet($pinRequest, lock: lock, theme: theme)
    }

    private var meta: [String] {
        var m: [String] = []
        if let y = tmdb?.year ?? details?.year ?? series.year { m.append(y) }
        if !seasons.isEmpty { m.append(loc("\(seasons.count) sezon", "\(seasons.count) season\(seasons.count == 1 ? "" : "s")")) }
        if let g = tmdb?.genres ?? details?.genre { m.append(g) }
        return m
    }

    /// Kaldığın bölüm (yoksa ilk bölüm)
    private var resumeEpisode: Episode? {
        if let key = store.lastEpisode[series.id], let ep = episodes.first(where: { $0.id == key }) {
            // Bölüm bittiyse (kayıt yoksa) sıradakine geç
            if store.progress(for: key) == nil, let i = episodes.firstIndex(of: ep), i + 1 < episodes.count {
                return episodes[i + 1]
            }
            return ep
        }
        return episodes.first
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if let ep = resumeEpisode {
                let started = store.lastEpisode[series.id] != nil
                Button {
                    play(ep)
                } label: {
                    Label(started ? loc("Devam et · \(ep.code)", "Resume · \(ep.code)") : loc("İzle · \(ep.code)", "Play · \(ep.code)"),
                          systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
            } else {
                Spacer()
            }
            FavoriteButton(on: store.isFavorite(series: series)) { store.toggleFavorite(series: series) }

            LockToggleButton(lockKey: LockKey.series(series),
                             groupLocked: store.isGroupLocked(.ser, series.group),
                             pinRequest: $pinRequest)
        }
    }

    private var seasonPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(seasons, id: \.self) { s in
                    Button {
                        season = s
                    } label: {
                        Text(loc("\(s). Sezon", "Season \(s)"))
                            .font(.subheadline.weight(season == s ? .semibold : .regular))
                            .foregroundStyle(season == s ? theme.onAccent : theme.text)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background {
                                if season == s {
                                    Capsule().fill(theme.accentGradient)
                                } else {
                                    Capsule().fill(theme.surface)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var episodeList: some View {
        LazyVStack(spacing: 10) {
            ForEach(episodes.filter { $0.season == season }) { ep in
                Button {
                    play(ep)
                } label: {
                    episodeRow(ep)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func episodeRow(_ ep: Episode) -> some View {
        let prog = store.progress(for: ep.id)
        let isLast = store.lastEpisode[series.id] == ep.id
        return HStack(spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                Group {
                    if let s = ep.image, let url = URL(string: s) {
                        RemoteImage(url: url, pixels: 400) { $0.resizable().scaledToFill() } placeholder: { theme.surface2 }
                    } else {
                        theme.surface2.overlay(Image(systemName: "play.fill").foregroundStyle(theme.textDim))
                    }
                }
                .frame(width: 112, height: 63)
                .clipped()
                if let p = prog {
                    GeometryReader { g in
                        VStack {
                            Spacer()
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.black.opacity(0.5))
                                Rectangle().fill(theme.accent).frame(width: g.size.width * p.fraction)
                            }
                            .frame(height: 3)
                        }
                    }
                }
            }
            .frame(width: 112, height: 63)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(loc("\(ep.number). Bölüm", "Episode \(ep.number)"))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isLast ? theme.accent : theme.textDim)
                Text(ep.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let d = ep.durationSecs, d > 0 {
                    Text(formatDuration(d))
                        .font(.caption)
                        .foregroundStyle(theme.textDim)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
    }

    private func play(_ ep: Episode) {
        let list = episodes.map { e in
            Channel(id: e.id, key: e.id, name: series.name, group: "\(e.code) · \(e.title)",
                    logo: e.image ?? series.poster, url: e.url, epgId: nil)
        }
        guard let idx = episodes.firstIndex(of: ep) else { return }
        playing = PlayRequest(list: list, index: idx, isLive: false,
                              startAt: store.progress(for: ep.id)?.position ?? 0, seriesId: series.id)
    }

    private func load() async {
        if let eps = series.episodes {
            episodes = eps
        } else if episodes.isEmpty, let p = store.active, p.kind == .xtream, let sid = series.seriesId {
            loading = true
            do {
                let r = try await XtreamAPI(p).seriesInfo(sid)
                details = r.details
                episodes = r.episodes
                if episodes.isEmpty { error = loc("Bu dizide bölüm bulunamadı.", "No episodes found for this series.") }
            } catch {
                self.error = Errors.describe(error)
            }
            loading = false
        }
        if let ep = resumeEpisode {
            season = ep.season
            if autoPlay {
                autoPlay = false
                play(ep)
            }
        } else if let first = seasons.first {
            season = first
        }
    }

    private func enrich() async {
        guard tmdb == nil else { return }
        var info: TmdbInfo?
        if Tmdb.allowed(itemId) {
            info = await Tmdb.lookup(tv: true, id: details?.tmdbId, name: series.name, year: series.year ?? details?.year, durationSecs: nil)
        }
        guard !Task.isCancelled else { return }
        if let info { withAnimation(.easeOut(duration: 0.25)) { tmdb = info } }
        store.setBackdrop(itemId, info?.arka ?? details?.backdrop)
    }

    private func markWrong() {
        Tmdb.markWrong(itemId)
        store.removeBackdrop(itemId)
        withAnimation(.easeOut(duration: 0.25)) { tmdb = nil }
        store.setBackdrop(itemId, details?.backdrop)
    }
}

/// "1 sa 52 dk" / "45 dk"
func formatDuration(_ seconds: Double) -> String {
    let mins = Int(seconds / 60)
    if mins >= 60 {
        return loc("\(mins / 60) sa \(mins % 60) dk", "\(mins / 60)h \(mins % 60)m")
    }
    return loc("\(max(mins, 1)) dk", "\(max(mins, 1)) min")
}
