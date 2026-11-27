import SwiftUI

@MainActor
struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AppStore
    @Environment(\.theme) private var theme

    @State private var showAdd = false
    @State private var toDelete: Playlist?
    @State private var renaming: Playlist?
    @State private var newName = ""
    @State private var showPrivacy = false

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()
                List {
                    listsSection
                    themeSection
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
        .sheet(isPresented: $showPrivacy) {
            InAppBrowser(url: URL(string: "https://barisguresci.com.tr/seyir/gizlilik.html")!)
                .ignoresSafeArea()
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
                                .lineLimit(1)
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
                showAdd = true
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
            parts.append(loc("\(store.channels.count) kanal", "\(store.channels.count) channels"))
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

// MARK: - Hakkında kartı (Android'deki kartla aynı içerik)

struct AboutCard: View {
    @Environment(\.theme) private var theme

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image("AppIconImage")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 68, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    (Text("Seyir ").foregroundColor(theme.text) + Text("IPTV").foregroundColor(theme.accent))
                        .font(.title2.weight(.heavy))
                    Text(loc("iPhone için ücretsiz IPTV oynatıcı", "Free IPTV player for iPhone"))
                        .font(.subheadline)
                        .foregroundStyle(theme.text.opacity(0.85))
                    Text(loc("Sürüm \(version)", "Version \(version)"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.accent)
                }
            }

            FlowChips(items: [loc("Reklamsız", "No ads"), loc("Ücretsiz", "Free"),
                              loc("Abonelik yok", "No subscription"), loc("Verilerin sende", "Your data stays with you")])

            VStack(alignment: .leading, spacing: 12) {
                bullet("lock.fill", loc("Liste adresin, kullanıcı adın ve şifren yalnızca bu cihazda saklanır. Hiçbir sunucuya gönderilmez.",
                                        "Your list address, username and password are stored only on this device. They are never sent to any server."))
                bullet("info.circle.fill", loc("Seyir IPTV hiçbir kanal, film ya da dizi sunmaz. Yalnızca senin servis sağlayıcından aldığın listeyi oynatır.",
                                               "Seyir IPTV does not provide any channels, movies or series. It only plays the list you get from your own provider."))
                bullet("heart.fill", loc("Hiçbir kazanç amacı olmadan, iyi bir izleme deneyimi için hazırlandı.",
                                         "Made without any profit motive, for a good viewing experience."))
                bullet("film.fill", loc("Film ve dizi bilgileri ile görselleri TMDB'den alınır. Bu ürün TMDB API'sini kullanır ancak TMDB tarafından onaylanmamış ya da sertifikalandırılmamıştır.",
                                        "Movie and series details and images come from TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB."))
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    TurkishFlag(height: 16)
                    Text(loc("Türkiye'de geliştirildi", "Made in Türkiye"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(theme.text)
                }
                Text("Barış Güreşçi")
                    .font(.custom("SnellRoundhand-Bold", size: 28))
                    .foregroundStyle(theme.accentGradient)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func bullet(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.footnote)
                .foregroundStyle(theme.accent)
                .frame(width: 20)
                .padding(.top, 1)
            Text(text)
                .font(.footnote)
                .foregroundStyle(theme.text.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Satıra sığmayan çipleri alt satıra geçiren basit dizilim.
struct FlowChips: View {
    @Environment(\.theme) private var theme
    let items: [String]

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items, id: \.self) { t in
                Text(t)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(theme.accent.opacity(0.15), in: Capsule())
                    .overlay(Capsule().stroke(theme.accent.opacity(0.35), lineWidth: 1))
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let sz = v.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > maxWidth {
                x = 0
                y += rowH + spacing
                rowH = 0
            }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let sz = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + sz.width > bounds.maxX {
                x = bounds.minX
                y += rowH + spacing
                rowH = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}
