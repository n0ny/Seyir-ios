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

            if let url = URL(string: "https://barisguresci.com.tr/seyir/gizlilik.html") {
                Link(destination: url) {
                    Label(loc("Gizlilik politikası", "Privacy policy"), systemImage: "hand.raised")
                        .foregroundStyle(theme.text)
                }
                .listRowBackground(theme.surface)
            }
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

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1"
        return "iOS \(v)"
    }

    var body: some View {
        VStack(spacing: 14) {
            EyeLogo(size: 84)
                .padding(.top, 8)
            VStack(spacing: 4) {
                Text("Seyir IPTV")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(theme.text)
                Text(version)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(theme.textDim)
            }
            Text(loc("Ücretsiz ve reklamsız IPTV oynatıcı. Uygulamada hazır kanal ya da liste yoktur; kendi listeni eklersin.",
                     "A free, ad-free IPTV player. The app contains no channels or lists; you add your own."))
                .font(.footnote)
                .foregroundStyle(theme.textDim)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)

            Divider().overlay(theme.textDim.opacity(0.3))

            HStack(spacing: 10) {
                TurkishFlag(height: 22)
                Text(loc("Türkiye'de geliştirildi", "Made in Türkiye"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.text)
            }
            Text("Barış Güreşçi")
                .font(.custom("SnellRoundhand-Bold", size: 30))
                .foregroundStyle(theme.accentGradient)
                .padding(.top, -4)

            Text(loc("Bu ürün TMDB API'sini kullanır ancak TMDB tarafından onaylanmamış ya da sertifikalandırılmamıştır.",
                     "This product uses the TMDB API but is not endorsed or certified by TMDB."))
                .font(.caption2)
                .foregroundStyle(theme.textDim)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
