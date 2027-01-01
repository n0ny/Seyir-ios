import SwiftUI

/// Favoriler sekmesi: izlemeye devam, favori kanallar, filmler ve diziler bir arada.
/// Kilitli içerik burada gösterilmez (Kilitli bölümünde durur).
@MainActor
struct FavoritesView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var lock: LockManager
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var epg: EPGStore
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var hSize

    @State private var path = NavigationPath()
    @State private var playing: PlayRequest?

    private var channels: [Channel] { store.favoriteChannels.filter { !store.isLocked($0) } }
    private var movies: [VodItem] { store.favoriteMovies.filter { !store.isLocked($0) } }
    private var series: [SeriesItem] { store.favoriteSeries.filter { !store.isLocked($0) } }
    private var continueMovies: [VodItem] { store.continueMovies.filter { !store.isLocked($0) } }
    private var continueSeries: [SeriesItem] { store.continueSeries.filter { !store.isLocked($0) } }

    private var posterWidth: CGFloat { hSize == .regular ? 160 : 116 }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                theme.background.ignoresSafeArea()
                if channels.isEmpty && movies.isEmpty && series.isEmpty && continueMovies.isEmpty && continueSeries.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 26) {
                            if !continueMovies.isEmpty || !continueSeries.isEmpty {
                                section(loc("İzlemeye devam", "Continue watching"), icon: "play.circle.fill",
                                        count: continueMovies.count + continueSeries.count) {
                                    ForEach(continueMovies) { m in
                                        PosterCard(title: m.name, url: m.posterURL, locked: false,
                                                   progress: store.progress(for: m.key)?.fraction, badge: nil)
                                            .frame(width: posterWidth)
                                            .onTapGesture { path.append(m) }
                                    }
                                    ForEach(continueSeries) { s in
                                        PosterCard(title: s.name, url: s.posterURL, locked: false, progress: nil,
                                                   badge: loc("Devam", "Resume"))
                                            .frame(width: posterWidth)
                                            .onTapGesture { path.append(s) }
                                    }
                                }
                            }

                            if !channels.isEmpty {
                                section(loc("Kanallar", "Channels"), icon: "dot.radiowaves.left.and.right", count: channels.count) {
                                    ForEach(channels) { ch in
                                        channelTile(ch)
                                            .onTapGesture {
                                                let idx = channels.firstIndex(where: { $0.id == ch.id }) ?? 0
                                                playing = PlayRequest(list: channels, index: idx)
                                            }
                                    }
                                }
                            }

                            if !movies.isEmpty {
                                section(loc("Filmler", "Movies"), icon: "film", count: movies.count) {
                                    ForEach(movies) { m in
                                        PosterCard(title: m.name, url: m.posterURL, locked: false,
                                                   progress: store.progress(for: m.key)?.fraction, badge: nil, favorite: true)
                                            .frame(width: posterWidth)
                                            .onTapGesture { path.append(m) }
                                    }
                                }
                            }

                            if !series.isEmpty {
                                section(loc("Diziler", "Series"), icon: "play.rectangle.on.rectangle", count: series.count) {
                                    ForEach(series) { s in
                                        PosterCard(title: s.name, url: s.posterURL, locked: false, progress: nil,
                                                   badge: nil, favorite: true)
                                            .frame(width: posterWidth)
                                            .onTapGesture { path.append(s) }
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 16)
                    }
                }
            }
            .navigationTitle(loc("Favoriler", "Favorites"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { SettingsButton() } }
            .navigationDestination(for: VodItem.self) { m in MovieDetailView(movie: m) }
            .navigationDestination(for: SeriesItem.self) { s in SeriesDetailView(series: s) }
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
    }

    // MARK: - Parçalar

    private func section<Content: View>(_ title: String, icon: String, count: Int,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(theme.accent)
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(theme.text)
                Text(formatCount(count))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.textDim)
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    content()
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func channelTile(_ ch: Channel) -> some View {
        let now = epg.current(for: ch)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                ChannelLogo(channel: ch, size: 48)
                Spacer()
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(Color.yellow)
            }
            Text(ch.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.text)
                .lineLimit(1)
            if let p = now {
                Text(p.title)
                    .font(.caption)
                    .foregroundStyle(theme.textDim)
                    .lineLimit(1)
                ThinProgress(value: programProgress(p), tint: theme.accent, track: theme.textDim.opacity(0.2))
            } else {
                Text(ch.groupTitle)
                    .font(.caption)
                    .foregroundStyle(theme.textDim)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .frame(width: hSize == .regular ? 220 : 170, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "star")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(theme.accentGradient)
            Text(loc("Henüz favori yok", "No favorites yet"))
                .font(.headline)
                .foregroundStyle(theme.text)
            Text(loc("Kanalların yanındaki ya da film ve dizi sayfasındaki yıldıza basınca burada toplanır. Yarım kalan film ve diziler de burada görünür.",
                     "Tap the star next to a channel or on a movie or series page to collect it here. Unfinished movies and series also appear here."))
                .font(.subheadline)
                .foregroundStyle(theme.textDim)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .padding(32)
    }
}
