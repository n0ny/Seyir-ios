import SwiftUI

@MainActor
struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var lock: LockManager
    @EnvironmentObject private var pro: ProStore
    @Environment(\.theme) private var theme

    @State private var showAdd = false
    @State private var showPaywall = false
    @State private var toDelete: Playlist?
    @State private var renaming: Playlist?
    @State private var newName = ""
    @State private var showPrivacy = false
    @State private var pinRequest: PinRequest?
    @State private var newPinRequest: PinRequest?

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()
                List {
                    if ProStore.enabled {
                        proSection
                    }
                    listsSection
                    themeSection
                    lockSection
                    languageSection
                    generalSection
                    Section {
                        AboutCard()
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle(loc("Ayarlar", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .themedBars(theme)
        }
        .pinSheet($pinRequest, lock: lock, theme: theme)
        .paywall($showPaywall, pro: pro, theme: theme)
        .pinSheet($newPinRequest, lock: lock, theme: theme, forceNew: true)
        .sheet(isPresented: $showPrivacy) {
            PrivacyView()
                .environment(\.theme, theme)
        }
        .sheet(isPresented: $showAdd) {
            AddPlaylistView()
                .environmentObject(store)
                .environment(\.theme, theme)
        }
        .alert(loc("Liste silinsin mi?", "Delete this list?"),
               isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
               presenting: toDelete) { p in
            Button(loc("Sil", "Delete"), role: .destructive) { store.remove(p) }
            Button(loc("Vazgeç", "Cancel"), role: .cancel) {}
        } message: { p in
            Text(loc("\"\(p.name)\" listesi, favorileri ve son izlenenleriyle birlikte bu cihazdan silinecek.",
                     "\"\(p.name)\" will be removed from this device together with its favorites and history."))
        }
        .alert(loc("Listeyi yeniden adlandır", "Rename list"),
               isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
               presenting: renaming) { p in
            TextField(loc("Liste adı", "List name"), text: $newName)
            Button(loc("Kaydet", "Save")) { store.rename(p, to: newName) }
            Button(loc("Vazgeç", "Cancel"), role: .cancel) {}
        }
    }

    // MARK: - Listeler

    private var listsSection: some View {
        Section {
            ForEach(store.playlists) { p in
                Button {
                    store.select(p)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: p.kind == .xtream ? "server.rack" : "link")
                            .foregroundStyle(theme.accent)
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name)
                                .foregroundStyle(theme.text)
                                .lineLimit(1)
                            Text(subtitle(for: p))
                                .font(.caption)
                                .foregroundStyle(theme.textDim)
                                .lineLimit(2)
                        }
                        Spacer()
                        if p.id == store.activeId {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(theme.accent)
                        }
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { toDelete = p } label: {
                        Label(loc("Sil", "Delete"), systemImage: "trash")
                    }
                    Button { newName = p.name; renaming = p } label: {
                        Label(loc("Ad", "Rename"), systemImage: "pencil")
                    }
                    .tint(.gray)
                }
                .contextMenu {
                    Button { newName = p.name; renaming = p } label: {
                        Label(loc("Yeniden adlandır", "Rename"), systemImage: "pencil")
                    }
                    Button(role: .destructive) { toDelete = p } label: {
                        Label(loc("Sil", "Delete"), systemImage: "trash")
                    }
                }
                .listRowBackground(theme.surface)
            }
            Button {
                if !pro.isPro && store.userListCount >= 1 { showPaywall = true } else { showAdd = true }
            } label: {
                Label(loc("Liste ekle", "Add list"), systemImage: "plus.circle.fill")
                    .foregroundStyle(theme.accent)
            }
            .listRowBackground(theme.surface)
        } header: {
            header(loc("Listeler", "Lists"))
        } footer: {
            Text(loc("Silmek ya da yeniden adlandırmak için listeyi sola kaydır.", "Swipe a list left to delete or rename it."))
                .foregroundStyle(theme.textDim)
        }
    }

    private func subtitle(for p: Playlist) -> String {
        var parts: [String] = [p.kind == .xtream ? "Xtream Codes" : "M3U"]
        if p.id == store.activeId {
            parts.append(loc("\(formatCount(store.channels.count)) kanal", "\(formatCount(store.channels.count)) channels"))
            if !store.movies.isEmpty {
                parts.append(loc("\(formatCount(store.movies.count)) film", "\(formatCount(store.movies.count)) movies"))
            }
            if !store.series.isEmpty {
                parts.append(loc("\(formatCount(store.series.count)) dizi", "\(formatCount(store.series.count)) series"))
            }
            if let exp = store.account?.expiry {
                let f = DateFormatter()
                f.locale = Locale(identifier: Lang.current == "en" ? "en_US" : "tr_TR")
                f.dateStyle = .medium
                parts.append(loc("bitiş \(f.string(from: exp))", "ends \(f.string(from: exp))"))
            }
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Tema

    private var themeSection: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
                ForEach(AppTheme.all) { t in
                    Button {
                        settings.themeId = t.id
                    } label: {
                        VStack(spacing: 8) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(t.background)
                                Circle()
                                    .fill(t.accentGradient)
                                    .frame(width: 26, height: 26)
                            }
                            .frame(height: 60)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(t.id == theme.id ? theme.accent : theme.textDim.opacity(0.25),
                                            lineWidth: t.id == theme.id ? 3 : 1)
                            )
                            Text(t.name)
                                .font(.caption.weight(t.id == theme.id ? .bold : .regular))
                                .foregroundStyle(theme.text)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.vertical, 6)
            .listRowBackground(theme.surface)
        } header: {
            header(loc("Tema", "Theme"))
        }
    }

    // MARK: - Seyir Pro

    private var proSection: some View {
        Section {
            Button {
                showPaywall = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: pro.isPro ? "checkmark.seal.fill" : "sparkles")
                        .font(.title3)
                        .foregroundStyle(theme.accentGradient)
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        (Text("Seyir ").foregroundColor(theme.text) + Text("Pro").foregroundColor(theme.accent))
                            .font(.headline)
                        Text(proSubtitle)
                            .font(.caption)
                            .foregroundStyle(theme.textDim)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(theme.textDim)
                }
            }
            .listRowBackground(theme.surface)

            testProToggle
        }
    }

    #if SIDELOAD
    /// Yalnız GitHub test sürümünde: Pro'yu açıp kapatarak dene.
    private var testProToggle: some View {
        Toggle(isOn: $pro.testPro) {
            Label(loc("Test: Pro açık (yalnız test sürümü)", "Test: Pro on (test build only)"), systemImage: "hammer")
                .foregroundStyle(theme.text)
        }
        .tint(theme.accent)
        .listRowBackground(theme.surface)
    }
    #else
    private var testProToggle: some View { EmptyView() }
    #endif

    private var proSubtitle: String {
        if pro.storePro {
            if pro.activePlan == "lifetime" { return loc("Sınırsız · etkin", "Lifetime · active") }
            if let exp = pro.expires {
                let f = DateFormatter()
                f.locale = Locale(identifier: Lang.current == "en" ? "en_US" : "tr_TR")
                f.dateStyle = .medium
                return loc("Yıllık · \(f.string(from: exp)) tarihinde yenilenir", "Yearly · renews \(f.string(from: exp))")
            }
            return loc("Yıllık · etkin", "Yearly · active")
        }
        if pro.isPro { return loc("Test sürümünde açık", "On in the test build") }
        return loc("Filmler, diziler, kilit ve daha fazlası", "Movies, series, lock and more")
    }

    // MARK: - Kilit

    @ViewBuilder
    private var lockSection: some View {
        if !pro.isPro && store.locks.isEmpty {
            Section {
                Button {
                    showPaywall = true
                } label: {
                    HStack {
                        Label(loc("Kilit ve Kilitli bölümü", "Lock and Locked section"), systemImage: "lock.fill")
                            .foregroundStyle(theme.text)
                        Spacer()
                        Text("PRO")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(theme.accentGradient, in: Capsule())
                    }
                }
                .listRowBackground(theme.surface)
            } header: {
                header(loc("Kilit", "Lock"))
            }
        } else {
            fullLockSection
        }
    }

    private var fullLockSection: some View {
        Section {
            Button {
                if lock.hasPin {
                    pinRequest = PinRequest(title: loc("Mevcut şifre", "Current PIN")) {
                        newPinRequest = PinRequest(title: "") {}
                    }
                } else {
                    newPinRequest = PinRequest(title: "") {}
                }
            } label: {
                Label(lock.hasPin ? loc("Şifreyi değiştir", "Change PIN") : loc("Şifre belirle", "Set a PIN"),
                      systemImage: "key")
                    .foregroundStyle(theme.text)
            }
            .listRowBackground(theme.surface)

            Picker(selection: askBinding) {
                ForEach(PinAsk.allCases) { a in
                    Text(a.label).tag(a)
                }
            } label: {
                Label(loc("Şifre sorulsun", "Ask for PIN"), systemImage: "clock")
                    .foregroundStyle(theme.text)
            }
            .listRowBackground(theme.surface)

            Toggle(isOn: hideBinding) {
                Label(loc("Kilitli içeriği listelerde gizle", "Hide locked content in lists"), systemImage: "eye.slash")
                    .foregroundStyle(theme.text)
            }
            .tint(theme.accent)
            .listRowBackground(theme.surface)

            NavigationLink {
                GroupLockView()
            } label: {
                Label(loc("Grupları kilitle", "Lock groups"), systemImage: "folder")
                    .foregroundStyle(theme.text)
            }
            .listRowBackground(theme.surface)

            if let label = lock.openLabel {
                Button {
                    lock.lockNow()
                } label: {
                    Label(label + " · " + loc("Şimdi kilitle", "Lock now"), systemImage: "lock.open.fill")
                        .foregroundStyle(Color.orange)
                }
                .listRowBackground(theme.surface)
            }
        } header: {
            header(loc("Kilit", "Lock"))
        } footer: {
            Text(loc("Kilitlemek serbesttir, kilidi kaldırmak şifre ister. Kilitli içerik \"Kilitli\" bölümünde toplanır. Şifreni unutursan uygulamayı silip yeniden kurman gerekir.",
                     "Locking is free, removing a lock needs the PIN. Locked content is collected in the \"Locked\" section. If you forget your PIN, you'll need to delete and reinstall the app."))
                .foregroundStyle(theme.textDim)
        }
    }

    /// Sıklığı değiştirmek şifre ister (şifre varsa).
    private var askBinding: Binding<PinAsk> {
        Binding(get: { lock.ask }, set: { newValue in
            guard newValue != lock.ask else { return }
            if lock.hasPin && !lock.isUnlocked {
                pinRequest = PinRequest(title: loc("Ayarı değiştirmek için şifre", "PIN to change this setting")) {
                    lock.ask = newValue
                }
            } else {
                lock.ask = newValue
            }
        })
    }

    /// Gizlemeyi kapatmak (kilitlileri göstermek) şifre ister.
    private var hideBinding: Binding<Bool> {
        Binding(get: { lock.hideLocked }, set: { newValue in
            if !newValue && lock.hasPin && !lock.isUnlocked {
                pinRequest = PinRequest(title: loc("Ayarı değiştirmek için şifre", "PIN to change this setting")) {
                    lock.hideLocked = false
                }
            } else {
                lock.hideLocked = newValue
            }
        })
    }

    // MARK: - Dil

    private var languageSection: some View {
        Section {
            Picker(selection: $settings.language) {
                Text(loc("Cihaz dili", "Device language")).tag("system")
                Text("🇹🇷  Türkçe").tag("tr")
                Text("🇬🇧  English").tag("en")
            } label: {
                Label("Dil · Language", systemImage: "globe")
                    .foregroundStyle(theme.text)
            }
            .listRowBackground(theme.surface)
        } header: {
            header("Dil · Language")
        }
    }

    // MARK: - Genel

    private var generalSection: some View {
        Section {
            Button(role: .destructive) {
                store.clearRecents()
            } label: {
                Label(loc("Son izlenenleri temizle", "Clear recently watched"), systemImage: "clock.arrow.circlepath")
            }
            .disabled(store.recents.isEmpty)
            .listRowBackground(theme.surface)

            Toggle(isOn: $settings.resumeOnLaunch) {
                Label(loc("Açılışta son kanalı aç", "Open last channel on launch"), systemImage: "play.circle")
                    .foregroundStyle(theme.text)
            }
            .tint(theme.accent)
            .listRowBackground(theme.surface)

            Button {
                showPrivacy = true
            } label: {
                Label(loc("Gizlilik politikası", "Privacy policy"), systemImage: "hand.raised")
                    .foregroundStyle(theme.text)
            }
            .listRowBackground(theme.surface)
        } header: {
            header(loc("Genel", "General"))
        }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(theme.textDim)
    }
}

// MARK: - Hakkında kartı

struct AboutCard: View {
    @Environment(\.theme) private var theme
    @State private var glow = false

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1"
    }

    var body: some View {
        VStack(spacing: 0) {
            hero
            VStack(alignment: .leading, spacing: 18) {
                badges
                VStack(alignment: .leading, spacing: 14) {
                    bullet("lock.shield.fill", loc("Liste adresin, kullanıcı adın ve şifren yalnızca bu cihazda saklanır. Hiçbir sunucuya gönderilmez.",
                                                   "Your list address, username and password are stored only on this device. They are never sent to any server."))
                    bullet("info.circle.fill", loc("Seyir IPTV hiçbir kanal, film veya dizi sunmaz. Yalnızca kendi servis sağlayıcından aldığın listeyi oynatır.",
                                                   "Seyir IPTV does not provide any channels, movies or series. It only plays the list you get from your own provider."))
                    bullet("gift.fill", loc("Tüm özellikler tamamen ücretsizdir. Kilitli özellik, abonelik veya ücretli sürüm yoktur.",
                                            "Every feature is completely free. No locked features, subscriptions or paid versions."))
                    bullet("film.fill", loc("Film ve dizi bilgileri ile afişler servis sağlayıcından gelir.",
                                            "Movie and series details and posters come from your provider."))
                }
            }
            .padding(20)

            footer
        }
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(LinearGradient(colors: [theme.accent.opacity(0.6), theme.accent2.opacity(0.15), .clear],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        )
        .onAppear {
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { glow = true }
        }
    }

    // Üst vitrin: parlayan simge, ad, sürüm
    private var hero: some View {
        ZStack {
            LinearGradient(colors: [theme.accent.opacity(0.35), theme.accent2.opacity(0.18), theme.surface],
                           startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(theme.accent.opacity(0.35))
                .frame(width: 180, height: 180)
                .blur(radius: 60)
                .scaleEffect(glow ? 1.15 : 0.9)
                .offset(y: -10)

            VStack(spacing: 12) {
                Image("AppIconImage")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 92, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(0.18), lineWidth: 1))
                    .shadow(color: theme.accent.opacity(glow ? 0.7 : 0.35), radius: glow ? 24 : 14)

                (Text("Seyir ").foregroundColor(theme.text)
                 + Text("IPTV").foregroundColor(theme.accent))
                    .font(.system(size: 30, weight: .heavy, design: .rounded))

                Text(loc("iPhone için ücretsiz IPTV oynatıcı", "Free IPTV player for iPhone"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.text.opacity(0.85))

                Text(loc("Sürüm \(version)", "Version \(version)"))
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(theme.accent.opacity(0.15), in: Capsule())
            }
            .padding(.top, 28)
            .padding(.bottom, 20)
        }
    }

    // Dört eşit rozet
    private var badges: some View {
        let items: [(String, String)] = [
            ("nosign", loc("Reklamsız", "Ad-free")),
            ("gift.fill", loc("Ücretsiz", "Free")),
            ("person.crop.circle.badge.xmark", loc("Üyeliksiz", "No sign-up")),
            ("eye.slash.fill", loc("Takipsiz", "No tracking")),
        ]
        return HStack(spacing: 8) {
            ForEach(items, id: \.1) { item in
                VStack(spacing: 6) {
                    Image(systemName: item.0)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.accentGradient)
                        .frame(height: 20)
                    Text(item.1)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(theme.surface2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(theme.accent.opacity(0.25), lineWidth: 1))
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Rectangle()
                .fill(LinearGradient(colors: [.clear, theme.textDim.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing))
                .frame(height: 1)
                .padding(.horizontal, 24)
                .padding(.bottom, 10)
            HStack(spacing: 10) {
                TurkishFlag(height: 20)
                Text(loc("Türkiye'de geliştirildi", "Made in Türkiye"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.text)
            }
            Text("Barış Güreşçi")
                .font(.custom("SnellRoundhand-Bold", size: 32))
                .foregroundStyle(theme.accentGradient)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 22)
    }

    private func bullet(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.accent)
                .frame(width: 28, height: 28)
                .background(theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(text)
                .font(.footnote)
                .foregroundStyle(theme.text.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 5)
        }
    }
}

// MARK: - Grupları kilitle

@MainActor
struct GroupLockView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var lock: LockManager
    @Environment(\.theme) private var theme
    @State private var pinRequest: PinRequest?

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            List {
                section(loc("Canlı kanal grupları", "Live channel groups"), kind: .live, groups: store.groups)
                section(loc("Film grupları", "Movie groups"), kind: .vod, groups: store.movieGroups)
                section(loc("Dizi grupları", "Series groups"), kind: .ser, groups: store.seriesGroups)
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle(loc("Grupları kilitle", "Lock groups"))
        .navigationBarTitleDisplayMode(.inline)
        .pinSheet($pinRequest, lock: lock, theme: theme)
    }

    @ViewBuilder
    private func section(_ title: String, kind: LibraryKind, groups: [String]) -> some View {
        if !groups.isEmpty {
            Section {
                ForEach(groups, id: \.self) { g in
                    Toggle(isOn: binding(kind, g)) {
                        Text(Channel.groupTitle(g))
                            .foregroundStyle(theme.text)
                    }
                    .tint(Color.orange)
                    .listRowBackground(theme.surface)
                }
            } header: {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.textDim)
            }
        }
    }

    private func binding(_ kind: LibraryKind, _ g: String) -> Binding<Bool> {
        let key = LockKey.group(kind, g)
        return Binding(get: { store.hasOwnLock(key) }, set: { on in
            if on {
                if lock.hasPin {
                    store.setLock(key, true)
                } else {
                    pinRequest = PinRequest(title: "") { store.setLock(key, true) }
                }
            } else if lock.isUnlocked {
                store.setLock(key, false)
            } else {
                pinRequest = PinRequest(title: loc("Kilidi kaldırmak için şifre", "PIN to remove the lock")) {
                    store.setLock(key, false)
                }
            }
        })
    }
}
