import SwiftUI

enum ChannelFilter: Hashable {
    case all
    case favorites
    case recents
    case group(String)
}

struct PlayRequest: Identifiable {
    let id = UUID()
    let list: [Channel]
    let index: Int
}

@MainActor
struct LiveView: View {
    /// Açılışta son kanal yalnızca bir kez açılsın (dil/tema değişince ekran yeniden kurulsa da).
    private static var didResume = false

    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.theme) private var theme

    @State private var filter: ChannelFilter = .all
    @State private var query = ""
    @State private var playing: PlayRequest?
    @State private var showAdd = false

    var body: some View {
        let list = visibleChannels
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    GroupChips(filter: $filter, groups: store.groups)
                    if let banner = expiryBanner {
                        banner
                    }
                    if let err = store.loadError, !store.channels.isEmpty {
                        refreshErrorBanner(err)
                    }
                    content(list)
                }
            }
            .navigationTitle(store.active?.name ?? "Seyir IPTV")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: loc("Kanal ara", "Search channels"))
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    playlistMenu
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if store.loading {
                        ProgressView()
                    } else {
                        Button {
                            store.reload()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .accessibilityLabel(loc("Yenile", "Refresh"))
                    }
                }
            }
            .themedBars(theme)
        }
        .fullScreenCover(item: $playing) { req in
            PlayerScreen(request: req)
                .environmentObject(store)
                .environment(\.theme, theme)
        }
        .sheet(isPresented: $showAdd) {
            AddPlaylistView()
                .environmentObject(store)
                .environment(\.theme, theme)
        }
        .onChange(of: store.activeId) { _ in
            filter = .all
            query = ""
        }
        .onAppear { resumeLastChannel() }
        .onChange(of: store.channels.count) { _ in resumeLastChannel() }
    }

    /// Uygulama açılınca son izlenen kanalı kaldığın yerden aç.
    private func resumeLastChannel() {
        guard !LiveView.didResume, !store.channels.isEmpty, playing == nil else { return }
        LiveView.didResume = true
        guard settings.resumeOnLaunch,
              let key = store.recents.first,
              let idx = store.channels.firstIndex(where: { $0.key == key }) else { return }
        playing = PlayRequest(list: store.channels, index: idx)
    }

    // MARK: - Liste

    private var visibleChannels: [Channel] {
        var base: [Channel]
        switch filter {
        case .all: base = store.channels
        case .favorites: base = store.favoriteChannels
        case .recents: base = store.recentChannels
        case .group(let g): base = store.channels.filter { $0.group == g }
        }
        let q = query.trimmed.searchKey
        if !q.isEmpty {
            base = base.filter { $0.sk.contains(q) }
        }
        return base
    }

    @ViewBuilder
    private func content(_ list: [Channel]) -> some View {
        if store.channels.isEmpty {
            if store.loading {
                stateView(icon: nil, title: loc("Kanallar yükleniyor…", "Loading channels…"), detail: nil)
            } else if let err = store.loadError {
                VStack(spacing: 16) {
                    stateView(icon: "wifi.exclamationmark", title: loc("Liste yüklenemedi", "Could not load the list"), detail: err)
                    Button(loc("Tekrar dene", "Try again")) { store.reload() }
                        .buttonStyle(PrimaryButtonStyle())
                        .frame(maxWidth: 260)
                }
                .frame(maxHeight: .infinity)
            } else {
                stateView(icon: "tv", title: loc("Bu listede kanal yok", "No channels in this list"), detail: nil)
            }
        } else if list.isEmpty {
            switch (filter, query.trimmed.isEmpty) {
            case (_, false):
                stateView(icon: "magnifyingglass", title: loc("Sonuç bulunamadı", "No results"), detail: nil)
            case (.favorites, true):
                stateView(icon: "star", title: loc("Henüz favori yok", "No favorites yet"),
                          detail: loc("Kanalın yanındaki yıldıza bas.", "Tap the star next to a channel."))
            case (.recents, true):
                stateView(icon: "clock", title: loc("Henüz bir şey izlemedin", "You haven't watched anything yet"), detail: nil)
            default:
                stateView(icon: "tv", title: loc("Kanal yok", "No channels"), detail: nil)
            }
        } else {
            List {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, ch in
                    ChannelRow(channel: ch, isFavorite: store.isFavorite(ch)) {
                        store.toggleFavorite(ch)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        playing = PlayRequest(list: list, index: i)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(theme.textDim.opacity(0.15))
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 12))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func stateView(icon: String?, title: String, detail: String?) -> some View {
        VStack(spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(theme.accent)
            } else {
                ProgressView().controlSize(.large)
            }
            Text(title)
                .font(.headline)
                .foregroundStyle(theme.text)
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(theme.textDim)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Üst menü

    private var playlistMenu: some View {
        Menu {
            Section(loc("Listeler", "Lists")) {
                ForEach(store.playlists) { p in
                    Button {
                        store.select(p)
                    } label: {
                        if p.id == store.activeId {
                            Label(p.name, systemImage: "checkmark")
                        } else {
                            Text(p.name)
                        }
                    }
                }
            }
            Button {
                showAdd = true
            } label: {
                Label(loc("Liste ekle", "Add list"), systemImage: "plus")
            }
        } label: {
            Image(systemName: "list.bullet.rectangle.portrait")
        }
        .accessibilityLabel(loc("Listeler", "Lists"))
    }

    // MARK: - Uyarılar

    private var expiryBanner: AnyView? {
        guard let exp = store.account?.expiry else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Date(), to: exp).day ?? 99
        guard days <= 7 else { return nil }
        let text = days < 0
            ? loc("Aboneliğin sona ermiş.", "Your subscription has expired.")
            : loc("Aboneliğin \(max(days, 0)) gün içinde bitiyor.", "Your subscription ends in \(max(days, 0)) days.")
        return AnyView(
            Label(text, systemImage: "calendar.badge.exclamationmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.orange)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
        )
    }

    private func refreshErrorBanner(_ err: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(loc("Güncellenemedi, kayıtlı liste gösteriliyor. ", "Couldn't refresh, showing the saved list. ") + err)
                .lineLimit(2)
        }
        .font(.caption)
        .foregroundStyle(Color.orange)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Grup çipleri (yatay kaydırmalı, sağ kenarda solma)

struct GroupChips: View {
    @Binding var filter: ChannelFilter
    let groups: [String]
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(.all, loc("Tümü", "All"), icon: "square.grid.2x2")
                    chip(.favorites, loc("Favoriler", "Favorites"), icon: "star.fill")
                    chip(.recents, loc("Son izlenenler", "Recently watched"), icon: "clock.arrow.circlepath")
                    ForEach(groups, id: \.self) { g in
                        chip(.group(g), Channel.groupTitle(g), icon: nil)
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, 48)
                .padding(.vertical, 10)
            }
            .onChange(of: filter) { f in
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(f, anchor: .center) }
            }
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

    private func chip(_ f: ChannelFilter, _ title: String, icon: String?) -> some View {
        let selected = filter == f
        return Button {
            filter = f
        } label: {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon).font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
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
        .id(f)
    }
}

// MARK: - Kanal satırı

struct ChannelRow: View {
    @Environment(\.theme) private var theme
    let channel: Channel
    let isFavorite: Bool
    let onFavorite: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ChannelLogo(channel: channel)
            VStack(alignment: .leading, spacing: 3) {
                Text(channel.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                Text(channel.groupTitle)
                    .font(.caption)
                    .foregroundStyle(theme.textDim)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action: onFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .font(.title3)
                    .foregroundStyle(isFavorite ? Color.yellow : theme.textDim.opacity(0.7))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isFavorite ? loc("Favorilerden çıkar", "Remove from favorites") : loc("Favorilere ekle", "Add to favorites"))
        }
    }
}
