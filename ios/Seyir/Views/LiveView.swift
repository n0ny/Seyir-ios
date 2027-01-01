import SwiftUI

enum ChannelFilter: Hashable {
    case all
    case favorites
    case recents
    case locked
    case group(String)
}

@MainActor
struct LiveView: View {
    /// Açılışta son kanal yalnızca bir kez açılsın (dil/tema değişince ekran yeniden kurulsa da).
    private static var didResume = false

    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var lock: LockManager
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var epg: EPGStore
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var hSize

    @State private var filter: ChannelFilter = .all
    @State private var query = ""
    @State private var playing: PlayRequest?
    @State private var showAdd = false
    @State private var pinRequest: PinRequest?
    @State private var showPaywall = false
    @State private var showGuide = false
    @State private var showMulti = false
    @State private var scheduleFor: Channel?
    @State private var editing: CategoryEditRequest?
    /// Açılışta kendiliğinden açılan yayın kapanınca seçilen açılış sayfasına geçilsin
    @State private var goToStartPage = false

    var body: some View {
        let list = visibleChannels
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    GroupChips(filter: filter,
                               groups: store.shownGroups(.live, hideLocked: lock.hideLocked),
                               lockedGroups: Set(store.groups.filter { store.isGroupLocked(.live, $0) }),
                               showLocked: pro.isPro || !store.locks.isEmpty,
                               counts: chipCounts,
                               onSelect: select,
                               onEdit: { editing = CategoryEditRequest(kind: .live, at: $0) },
                               onFront: { store.moveGroupToFront(.live, $0) },
                               onHide: { g in withAnimation { store.hideGroup(.live, g) } },
                               onLock: { toggleLock(LockKey.group(.live, $0)) })
                    LockOpenBadge()
                    if let banner = expiryBanner {
                        banner
                    }
                    if let err = store.loadError, !store.channels.isEmpty {
                        refreshErrorBanner(err)
                    }
                    content(list)
                }
                HiddenCategoryBar(kind: .live)
            }
            .navigationTitle(store.active?.name ?? "Seyir IPTV")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: loc("Kanal ara", "Search channels"))
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    HStack(spacing: 12) {
                        playlistMenu
                        if store.loading { ProgressView() }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showMulti = true
                    } label: {
                        Image(systemName: "rectangle.split.2x2")
                    }
                    .accessibilityLabel(loc("Çoklu ekran", "Multi-view"))
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showGuide = true
                    } label: {
                        Image(systemName: "calendar")
                    }
                    .accessibilityLabel(loc("Rehber", "Guide"))
                }
                ToolbarItem(placement: .navigationBarTrailing) { SettingsButton() }
            }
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
        .fullScreenCover(isPresented: $showMulti) {
            MultiViewScreen(channels: store.shownChannels.filter { !store.isLocked($0) })
                .environment(\.theme, theme)
        }
        .sheet(isPresented: $showGuide) {
            GuideView(channels: list, onPlay: { ch in play(list, ch) }, onReplay: { req in playing = req })
                .environmentObject(epg)
                .environmentObject(store)
                .environment(\.theme, theme)
        }
        .sheet(item: $scheduleFor) { ch in
            EPGScheduleSheet(channel: ch, onPlay: { play(list, ch) }, onReplay: { req in playing = req })
                .environmentObject(epg)
                .environmentObject(store)
                .environment(\.theme, theme)
        }
        .sheet(isPresented: $showAdd) {
            AddPlaylistView()
                .environmentObject(store)
                .environment(\.theme, theme)
        }
        .sheet(item: $editing) { r in
            CategoryEditorSheet(request: r)
                .environmentObject(store)
                .environment(\.theme, theme)
        }
        .onChange(of: store.activeId) { _ in
            filter = .all
            query = ""
        }
        .onChange(of: store.layouts) { _ in
            // Açık olan kategori gizlendiyse "Tümü"ne dön
            if case .group(let g) = filter, store.hiddenGroups(.live).contains(g) { filter = .all }
        }
        .onChange(of: playing?.id) { id in
            guard id == nil, goToStartPage else { return }
            goToStartPage = false
            settings.tab = settings.startPage.tab
        }
        .pinSheet($pinRequest, lock: lock, theme: theme)
        .paywall($showPaywall, pro: pro, theme: theme)
        .onAppear { resumeLastChannel(); takeRequest() }
        .onChange(of: settings.liveRequest) { _ in takeRequest() }
        .onReceive(NotificationRouter.shared.$openChannel) { target in
            // Hatırlatıcı bildirimine dokunuldu: o kanalı aç
            guard let t = target else { return }
            NotificationRouter.shared.openChannel = nil
            if store.activeId != t.playlistId, let p = store.playlists.first(where: { $0.id == t.playlistId }) {
                store.select(p)
            }
            LiveView.didResume = true
            if let ch = store.channels.first(where: { $0.key == t.channelKey }) {
                playing = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { play(store.channels, ch) }
            }
        }
        .onChange(of: store.channels.count) { _ in resumeLastChannel() }
        .onChange(of: lock.sessionUnlocked) { _ in leaveLockedIfNeeded() }
        .onChange(of: lock.unlockedUntil) { _ in leaveLockedIfNeeded() }
    }

    /// Çiplerdeki adetler
    private var chipCounts: [ChannelFilter: Int] {
        var d: [ChannelFilter: Int] = [
            .all: store.shownCount(.live),
            .favorites: store.favoriteChannels.count,
            .recents: store.recentChannels.count,
        ]
        for (g, n) in store.groupCounts { d[.group(g)] = n }
        return d
    }

    // MARK: - Kilit

    private func select(_ f: ChannelFilter) {
        let needsPin: Bool
        switch f {
        case .locked: needsPin = true
        case .group(let g): needsPin = store.isGroupLocked(.live, g)
        default: needsPin = false
        }
        if needsPin && !lock.isUnlocked {
            pinRequest = PinRequest(title: loc("Kilitli içerik", "Locked content")) { filter = f }
        } else {
            filter = f
        }
    }

    /// 15 dk dolunca ya da kilitlenince kilitli bölümden çık.
    private func leaveLockedIfNeeded() {
        guard !lock.isUnlocked, lock.ask != .every else { return }
        switch filter {
        case .locked: filter = .all
        case .group(let g) where store.isGroupLocked(.live, g): filter = .all
        default: break
        }
    }

    /// Kilitli kanal: şifre sorulur. Kanal değiştirirken kilitli kanallar atlanır.
    private func play(_ list: [Channel], _ ch: Channel) {
        let locked = store.isLocked(ch)
        let start = {
            let playable = list.filter { $0.id == ch.id || !store.isLocked($0) }
            let idx = playable.firstIndex(where: { $0.id == ch.id }) ?? 0
            playing = PlayRequest(list: playable, index: idx)
        }
        if locked && !lock.isUnlocked {
            pinRequest = PinRequest(title: loc("Kilitli kanal", "Locked channel"), action: start)
        } else {
            start()
        }
    }

    private func toggleLock(_ key: String) {
        if store.hasOwnLock(key) {
            if lock.isUnlocked {
                store.setLock(key, false)
            } else {
                pinRequest = PinRequest(title: loc("Kilidi kaldırmak için şifre", "PIN to remove the lock")) {
                    store.setLock(key, false)
                }
            }
        } else if !pro.isPro {
            showPaywall = true
        } else if !lock.hasPin {
            pinRequest = PinRequest(title: "") { store.setLock(key, true) }
        } else {
            store.setLock(key, true)
        }
    }

    /// Ana sayfadaki "Tümü"
    private func takeRequest() {
        guard let f = settings.liveRequest else { return }
        query = ""
        filter = f
        DispatchQueue.main.async { settings.liveRequest = nil }
    }

    /// Uygulama açılınca son izlenen kanalı kaldığın yerden aç.
    private func resumeLastChannel() {
        guard !LiveView.didResume, !store.channels.isEmpty, playing == nil else { return }
        LiveView.didResume = true
        // Ekran görüntüsü kipi: -uiPlay YES → ilk kanalı aç
        if UserDefaults.standard.bool(forKey: "uiPlay") {
            playing = PlayRequest(list: store.channels, index: 0)
            return
        }
        guard settings.resumeOnLaunch else { return }
        guard let req = resumeRequest() else {
            settings.tab = settings.startPage.tab
            return
        }
        goToStartPage = settings.startPage != .live
        playing = req
    }

    private func resumeRequest() -> PlayRequest? {
        // Son izlenen film/bölüm varsa onu kaldığı saniyeden aç
        if let req = lastVodRequest() { return req }
        guard let key = store.recents.first,
              let ch = store.channels.first(where: { $0.key == key }),
              !store.isLocked(ch) else { return nil }
        let hidden = store.hiddenGroups(.live)
        let playable = store.channels.filter { $0.id == ch.id || (!store.isLocked($0) && !hidden.contains($0.group)) }
        guard let idx = playable.firstIndex(where: { $0.id == ch.id }) else { return nil }
        return PlayRequest(list: playable, index: idx)
    }

    /// En son film ya da dizi bölümü izlendiyse (ve bitmediyse) onu açacak istek
    private func lastVodRequest() -> PlayRequest? {
        guard let lp = LastPlay.load(), lp.playlistId == store.activeId, let ch = lp.current else { return nil }
        // Bitmiş ya da hiç ilerlememiş içerikte canlıya dön
        guard let prog = store.progress(for: ch.key), prog.position >= 10 else { return nil }
        if let sid = lp.seriesId {
            guard let s = store.series.first(where: { $0.id == sid }), !store.isLocked(s) else { return nil }
        } else {
            guard let m = store.movies.first(where: { $0.key == ch.key }), !store.isLocked(m) else { return nil }
        }
        return PlayRequest(list: lp.list, index: lp.index, isLive: false,
                           startAt: prog.position, seriesId: lp.seriesId)
    }

    // MARK: - Liste

    private var visibleChannels: [Channel] {
        var base: [Channel]
        switch filter {
        case .all: base = store.shownChannels
        case .favorites: base = store.favoriteChannels
        case .recents: base = store.recentChannels
        case .locked: base = store.channels.filter { store.isLocked($0) }
        case .group(let g): base = store.channels.filter { $0.group == g }
        }
        // Ayarlar > Yayın akışı > "Yalnız yayın akışı olan kanallar"
        if settings.onlyWithEPG && settings.epgEnabled && epg.hasData {
            base = base.filter { epg.hasSchedule($0) }
        }
        // "Kilitli içeriği listelerde gizle": kilitliler yalnız Kilitli bölümünde (ve açılmış kilitli grupta)
        if lock.hideLocked {
            switch filter {
            case .locked: break
            case .group(let g) where store.isGroupLocked(.live, g): break
            default: base = base.filter { !store.isLocked($0) }
            }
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
            case (.locked, true):
                stateView(icon: "lock", title: loc("Kilitli kanal yok", "No locked channels"),
                          detail: loc("Kanala basılı tutup \"Kilitle\"yi seç.", "Long-press a channel and choose \"Lock\"."))
            default:
                stateView(icon: "tv", title: loc("Kanal yok", "No channels"),
                          detail: store.hiddenGroups(.live).isEmpty ? nil : hiddenCategoriesNote)
            }
        } else {
            if hSize == .regular {
                // iPad: kanal kartları ızgarası
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 12)], spacing: 12) {
                        ForEach(list) { ch in
                            channelItem(ch, list)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.immediately)
                .refreshable { store.reload() }
            } else {
                List {
                    ForEach(list) { ch in
                        channelItem(ch, list)
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(theme.textDim.opacity(0.15))
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 12))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.immediately)
                .refreshable { store.reload() }
            }
        }
    }

    /// Kanal satırı/kartı: dokun → oynat, basılı tut → favori, yayın akışı, kilit
    private func channelItem(_ ch: Channel, _ list: [Channel]) -> some View {
        let locked = store.isLocked(ch)
        return ChannelRow(channel: ch, isFavorite: store.isFavorite(ch), isLocked: locked,
                          now: locked ? nil : epg.current(for: ch)) {
            store.toggleFavorite(ch)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            play(list, ch)
        }
        .contextMenu {
            Button {
                store.toggleFavorite(ch)
            } label: {
                if store.isFavorite(ch) {
                    Label(loc("Favorilerden çıkar", "Remove from favorites"), systemImage: "star.slash")
                } else {
                    Label(loc("Favorilere ekle", "Add to favorites"), systemImage: "star")
                }
            }
            if !locked {
                Button {
                    scheduleFor = ch
                } label: {
                    Label(loc("Yayın akışı", "TV guide"), systemImage: "calendar")
                }
            }
            Button {
                toggleLock(LockKey.channel(ch))
            } label: {
                if store.hasOwnLock(LockKey.channel(ch)) {
                    Label(loc("Kilidi kaldır", "Remove lock"), systemImage: "lock.open")
                } else {
                    Label(loc("Kilitle", "Lock"), systemImage: "lock")
                }
            }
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
            Button { store.reload() } label: {
                Label(loc("Listeyi yenile", "Refresh list"), systemImage: "arrow.clockwise")
            }
            .disabled(store.loading)
            Button {
                if !pro.isPro && store.userListCount >= 1 { showPaywall = true } else { showAdd = true }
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
    let filter: ChannelFilter
    let groups: [String]
    let lockedGroups: Set<String>
    var showLocked: Bool = true
    var counts: [ChannelFilter: Int] = [:]
    let onSelect: (ChannelFilter) -> Void
    let onEdit: (String) -> Void
    let onFront: (String) -> Void
    let onHide: (String) -> Void
    let onLock: (String) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(.all, loc("Tümü", "All"), icon: "square.grid.2x2")
                    chip(.favorites, loc("Favoriler", "Favorites"), icon: "star.fill")
                    chip(.recents, loc("Son izlenenler", "Recently watched"), icon: "clock.arrow.circlepath")
                    if showLocked {
                        chip(.locked, loc("Kilitli", "Locked"), icon: "lock.fill")
                    }
                    ForEach(groups, id: \.self) { g in
                        chip(.group(g), Channel.groupTitle(g), icon: lockedGroups.contains(g) ? "lock.fill" : nil)
                            .contentShape(.contextMenuPreview, Capsule())
                            .contextMenu {
                                categoryMenuItems(locked: lockedGroups.contains(g), edit: { onEdit(g) }, front: { onFront(g) },
                                                  hide: { onHide(g) }, lock: { onLock(g) })
                            }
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
            onSelect(f)
        } label: {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon).font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                if let n = counts[f], n > 0 {
                    Text(formatCount(n))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .opacity(0.7)
                }
            }
            .foregroundStyle(selected ? theme.onAccent : theme.text)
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
    var isLocked: Bool = false
    /// Şimdi oynayan program (yayın akışı)
    var now: EPGProgram? = nil
    let onFavorite: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                ChannelLogo(channel: channel)
                if isLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(Color.orange, in: Circle())
                        .offset(x: 4, y: 4)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(channel.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                    if channel.archiveDays != nil {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(theme.accent)
                            .accessibilityLabel(loc("Tekrar izlenebilir", "Replay available"))
                    }
                }
                if let p = now {
                    HStack(spacing: 4) {
                        Text(clockText(p.start))
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(theme.accent)
                        Text(p.title)
                            .font(.caption)
                            .foregroundStyle(theme.text.opacity(0.85))
                            .lineLimit(1)
                    }
                    ThinProgress(value: programProgress(p), tint: theme.accent, track: theme.textDim.opacity(0.2))
                        .frame(maxWidth: 160)
                } else {
                    Text(channel.groupTitle)
                        .font(.caption)
                        .foregroundStyle(theme.textDim)
                        .lineLimit(1)
                }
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
