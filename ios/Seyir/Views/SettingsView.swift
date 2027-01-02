import SwiftUI

@MainActor
struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var lock: LockManager
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var epg: EPGStore
    @Environment(\.theme) private var theme

    @State private var showAdd = false
    @State private var showPaywall = false
    @State private var confirmClearCache = false
    @State private var exportDoc: BackupDocument?
    @State private var showExporter = false
    @State private var backupMessage: String?
    @State private var confirmRestore = false
    @State private var toDelete: Playlist?
    @State private var renaming: Playlist?
    @State private var newName = ""
    @State private var showPrivacy = false
    @State private var pinRequest: PinRequest?
    @State private var newPinRequest: PinRequest?
    @State private var atRoot = true
    @State private var showWhatsNew = false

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
                    playerSection
                    epgSection
                    lockSection
                    languageSection
                    generalSection
                    deviceSection
                    Section {
                        Button { showWhatsNew = true } label: {
                            Label(loc("Bu sürümde neler yeni", "What's new in this version"), systemImage: "sparkles")
                                .foregroundStyle(theme.text)
                        }
                        .listRowBackground(theme.surface)
                    }
                    Section {
                        AboutCard()
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                .scrollContentBackground(.hidden)
                .frame(maxWidth: 820)
            }
            .navigationTitle(loc("Ayarlar", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { settings.settingsOpen = false } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").fontWeight(.semibold)
                            Text(loc("Geri", "Back"))
                        }
                    }
                }
            }
            .themedBars(theme)
            .onAppear { atRoot = true }
            .onDisappear { atRoot = false }
        }
        // Soldan kaydırınca kapansın (alt sayfalarda iOS'un kendi geri hareketi çalışır)
        .simultaneousGesture(DragGesture(minimumDistance: 25).onEnded { v in
            if atRoot && v.startLocation.x < 28 && v.translation.width > 70 && abs(v.translation.height) < 80 { settings.settingsOpen = false }
        })
        .overlay { if showWhatsNew { WhatsNewCard { showWhatsNew = false } } }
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
        .alert(loc("Yedekten geri yüklensin mi?", "Restore from a backup?"), isPresented: $confirmRestore) {
            Button(loc("Dosya seç", "Choose file")) {
                // Soru penceresi kapandıktan sonra dosya seçiciyi aç
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { pickBackup() }
            }
            Button(loc("Vazgeç", "Cancel"), role: .cancel) {}
        } message: {
            Text(loc("Bu cihazdaki listeler, favoriler, kaldığın yerler, kilitler ve ayarlar yedektekilerle değiştirilecek.",
                     "Lists, favorites, resume positions, locks and settings on this device will be replaced by the backup."))
        }
        .alert(backupMessage ?? "", isPresented: Binding(get: { backupMessage != nil }, set: { if !$0 { backupMessage = nil } })) {
            Button(loc("Tamam", "OK"), role: .cancel) {}
        }
    }

    /// Yedek dosyasını seçtir ve hemen geri yükle
    private func pickBackup() {
        FilePick.open(types: [.json, .plainText, .text, .data]) { url in
            guard let url else { return }
            let ok = url.startAccessingSecurityScopedResource()
            let data = try? Data(contentsOf: url)
            if ok { url.stopAccessingSecurityScopedResource() }
            var text: String
            if let data {
                do {
                    let n = try Backup.restore(data)
                    settings.reloadFromDefaults()
                    lock.reload()
                    store.reloadFromDisk()
                    text = loc("Yedek geri yüklendi: \(n) liste.", "Backup restored: \(n) lists.")
                } catch {
                    text = error.localizedDescription
                }
            } else {
                text = loc("Dosya okunamadı.", "Couldn't read the file.")
            }
            // Seçici kapanırken pencere açılamaz; kısa bekle
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { backupMessage = text }
        }
    }

    /// Dosyadan eklenen listenin dosyasını değiştir; okunamazsa eski liste kalır
    private func pickListFile(for p: Playlist) {
        // Basılı tutma menüsü kapandıktan sonra dosya seçiciyi aç
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            FilePick.openList { file in
                guard let file else { return }
                Task {
                    var text = loc("Liste dosyası değiştirildi.", "The list file was replaced.")
                    do {
                        try await store.replaceFile(of: p, data: file.data, name: file.name)
                    } catch {
                        text = error.localizedDescription + "\n" + loc("Eski liste duruyor.", "Your old list is still here.")
                    }
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    backupMessage = text
                }
            }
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
                        Image(systemName: p.kind == .xtream ? "server.rack" : (p.isFile ? "doc.text" : "link"))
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
                    if p.isFile {
                        Button { pickListFile(for: p) } label: {
                            Label(loc("Dosyayı yeniden seç", "Choose the file again"), systemImage: "doc.badge.arrow.up")
                        }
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

            if store.active != nil {
                NavigationLink {
                    CategoryEditorView()
                } label: {
                    Label(loc("Kategorileri düzenle", "Edit categories"), systemImage: "line.3.horizontal.decrease")
                        .foregroundStyle(theme.text)
                }
                .listRowBackground(theme.surface)
            }
        } header: {
            header(loc("Listeler", "Lists"))
        } footer: {
            Text(loc("Silmek ya da yeniden adlandırmak için listeyi sola kaydır.", "Swipe a list left to delete or rename it."))
                .foregroundStyle(theme.textDim)
        }
    }

    private func subtitle(for p: Playlist) -> String {
        var parts: [String] = [p.kindLabel]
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

            Picker(selection: $settings.posterSize) {
                ForEach(PosterSize.allCases) { Text($0.label).tag($0) }
            } label: {
                Label(loc("Afiş boyutu", "Poster size"), systemImage: "square.grid.3x2")
                    .foregroundStyle(theme.text)
            }
            .listRowBackground(theme.surface)
        } header: {
            header(loc("Görünüm", "Appearance"))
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
                            .foregroundStyle(theme.onAccent)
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

    // MARK: - Oynatıcı

    /// Her ayarın açıklaması kendi satırının hemen altında (iOS Ayarlar'daki gibi)
    private func hint(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(theme.textDim)
    }

    private var playerSection: some View {
        Group {
            Section {
                Picker(selection: $settings.boostDefault) {
                    Text(loc("Kapalı", "Off")).tag(0)
                    Text(loc("1. kademe", "Level 1")).tag(1)
                    Text(loc("2. kademe", "Level 2")).tag(2)
                    Text(loc("3. kademe", "Level 3")).tag(3)
                } label: {
                    Label(loc("Ses güçlendirici", "Volume boost"), systemImage: "speaker.wave.3.fill")
                        .foregroundStyle(theme.text)
                }
                .listRowBackground(theme.surface)
            } header: {
                header(loc("Oynatıcı", "Player"))
            } footer: {
                hint(loc("Bazı yayınlarda ses düşükse açın. Oynatıcıdaki hoparlör düğmesiyle 1 → 2 → 3 diye artırabilirsiniz; cızırtı olursa bir kademe düşürün. Burada seçilen kademe oynatıcı açılırken kullanılır.",
                         "Turn on if some streams are too quiet. Raise it step by step (1 → 2 → 3) with the speaker button in the player; lower it one step if it crackles. The level chosen here is used when the player opens."))
            }

            Section {
                Picker(selection: $settings.bufferMs) {
                    Text(loc("Hızlı (1 sn)", "Fast (1 s)")).tag(1000)
                    Text(loc("Normal (1,5 sn)", "Normal (1.5 s)")).tag(1500)
                    Text(loc("Kararlı (3 sn)", "Stable (3 s)")).tag(3000)
                    Text(loc("Çok kararlı (5 sn)", "Very stable (5 s)")).tag(5000)
                } label: {
                    Label(loc("Arabellek", "Buffer"), systemImage: "hourglass")
                        .foregroundStyle(theme.text)
                }
                .listRowBackground(theme.surface)
            } footer: {
                hint(loc("Görüntü sık takılıyorsa \"Kararlı\"yı seçin; kanal biraz geç açılır ama daha az donar.",
                         "If the picture often stutters, choose \"Stable\"; channels open a little later but freeze less."))
            }

            Section {
                Picker(selection: $settings.audioLang) {
                    Text(loc("Yayının varsayılanı", "Stream default")).tag("")
                    Text("Türkçe").tag("tr")
                    Text("English").tag("en")
                } label: {
                    Label(loc("Tercih edilen ses dili", "Preferred audio language"), systemImage: "waveform")
                        .foregroundStyle(theme.text)
                }
                .listRowBackground(theme.surface)
            } footer: {
                hint(loc("Birden çok ses dili olan film ve kanallarda önce bu dil seçilir.",
                         "For movies and channels with several audio languages, this one is picked first."))
            }

            Section {
                NavigationLink {
                    SubtitleLookView()
                } label: {
                    Label(loc("Altyazı görünümü", "Subtitle appearance"), systemImage: "captions.bubble")
                        .foregroundStyle(theme.text)
                }
                .listRowBackground(theme.surface)
            }

            if store.active?.kind == .xtream {
                Section {
                    Picker(selection: Binding(get: { settings.liveFormat }, set: { v in
                        guard v != settings.liveFormat else { return }
                        settings.liveFormat = v
                        store.reload()
                    })) {
                        Text("TS").tag("ts")
                        Text("HLS (m3u8)").tag("m3u8")
                    } label: {
                        Label(loc("Canlı yayın biçimi", "Live stream format"), systemImage: "antenna.radiowaves.left.and.right")
                            .foregroundStyle(theme.text)
                    }
                    .listRowBackground(theme.surface)
                } footer: {
                    hint(loc("Bazı kanallar açılmıyor ya da takılıyorsa HLS'yi deneyin. Değiştirince liste yeniden yüklenir.",
                             "If some channels don't open or stutter, try HLS. The list reloads when you change it."))
                }
            }

            Section {
                Toggle(isOn: $settings.bgAudio) {
                    Label(loc("Arka planda sesi sürdür", "Keep audio in background"), systemImage: "speaker.badge.exclamationmark")
                        .foregroundStyle(theme.text)
                }
                .tint(theme.accent)
                .listRowBackground(theme.surface)
            } footer: {
                hint(loc("Uygulamadan çıkınca ya da ekran kilitlenince ses devam eder; kilit ekranından duraklatıp kanal değiştirebilirsiniz. Kapalıysa oynatma duraklar, dönünce devam eder.",
                         "Audio continues when you leave the app or lock the screen; you can pause or switch channels from the lock screen. When off, playback pauses and resumes when you return."))
            }

            Section {
                Toggle(isOn: $settings.autoNext) {
                    Label(loc("Sonraki bölümü otomatik başlat", "Autoplay next episode"), systemImage: "forward.end.alt")
                        .foregroundStyle(theme.text)
                }
                .tint(theme.accent)
                .listRowBackground(theme.surface)
            } footer: {
                hint(loc("Dizide bölüm bitince sıradaki bölüm kendiliğinden başlar.",
                         "When an episode ends, the next one starts on its own."))
            }

            Section {
                Toggle(isOn: $settings.richInfo) {
                    Label(loc("Zengin film bilgisi (TMDB)", "Rich movie details (TMDB)"), systemImage: "film.stack")
                        .foregroundStyle(theme.text)
                }
                .tint(theme.accent)
                .listRowBackground(theme.surface)
            } footer: {
                hint(loc("Film ve dizi sayfasında oyuncular, fragman ve geniş görsel gösterilir. Kapalıyken film adları TMDB'de aranmaz.",
                         "Shows the cast, trailer and wide image on movie and series pages. When off, titles aren't looked up on TMDB."))
            }
        }
    }

    // MARK: - Yayın akışı

    private var epgSection: some View {
        Section {
            Toggle(isOn: Binding(get: { settings.epgEnabled }, set: { v in
                settings.epgEnabled = v
                epg.ensure(playlist: store.active, url: store.epgURL, channels: store.channels, force: v)
            })) {
                Label(loc("Yayın akışını göster", "Show TV guide"), systemImage: "calendar")
                    .foregroundStyle(theme.text)
            }
            .tint(theme.accent)
            .listRowBackground(theme.surface)

            if settings.epgEnabled {
                Stepper(value: Binding(get: { settings.epgShift }, set: { v in
                    settings.epgShift = v
                    epg.touch()
                }), in: -12...12) {
                    HStack {
                        Label(loc("Zaman kaydırma", "Time shift"), systemImage: "clock.arrow.2.circlepath")
                            .foregroundStyle(theme.text)
                        Spacer()
                        Text(settings.epgShift == 0 ? loc("Yok", "None")
                             : (settings.epgShift > 0 ? "+\(settings.epgShift) " : "\(settings.epgShift) ") + loc("sa", "h"))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(theme.textDim)
                    }
                }
                .listRowBackground(theme.surface)

                Toggle(isOn: $settings.onlyWithEPG) {
                    Label(loc("Yalnız yayın akışı olan kanallar", "Only channels with a guide"), systemImage: "line.3.horizontal.decrease.circle")
                        .foregroundStyle(theme.text)
                }
                .tint(theme.accent)
                .listRowBackground(theme.surface)

                NavigationLink {
                    RemindersView()
                } label: {
                    HStack {
                        Label(loc("Hatırlatıcılarım", "My reminders"), systemImage: "bell")
                            .foregroundStyle(theme.text)
                        Spacer()
                        Text(formatCount(ReminderStore.shared.items.count))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(theme.textDim)
                    }
                }
                .listRowBackground(theme.surface)

                Button {
                    epg.ensure(playlist: store.active, url: store.epgURL, channels: store.channels, force: true)
                } label: {
                    HStack {
                        Label(loc("Yayın akışını şimdi güncelle", "Update guide now"), systemImage: "arrow.triangle.2.circlepath")
                            .foregroundStyle(theme.text)
                        Spacer()
                        if epg.loading { ProgressView() }
                    }
                }
                .disabled(epg.loading || store.epgURL == nil)
                .listRowBackground(theme.surface)
            }
        } header: {
            header(loc("Yayın akışı", "TV guide"))
        } footer: {
            Text(epgStatus)
                .foregroundStyle(theme.textDim)
        }
    }

    private var epgStatus: String {
        if !settings.epgEnabled { return loc("Kapalı.", "Off.") }
        if store.epgURL == nil {
            return loc("Bu liste yayın akışı adresi göndermiyor.", "This list does not provide a guide address.")
        }
        if epg.loading { return loc("İndiriliyor… Büyük listelerde bir dakika sürebilir.", "Downloading… This can take a minute for big lists.") }
        if let e = epg.errorText { return e }
        var parts: [String] = []
        parts.append(loc("\(formatCount(epg.channelCount)) kanal · \(formatCount(epg.programCount)) program",
                         "\(formatCount(epg.channelCount)) channels · \(formatCount(epg.programCount)) programs"))
        if let d = epg.lastUpdated {
            let f = DateFormatter()
            f.locale = Locale(identifier: Lang.current == "en" ? "en_GB" : "tr_TR")
            f.dateStyle = .short
            f.timeStyle = .short
            parts.append(loc("Son güncelleme: \(f.string(from: d))", "Last update: \(f.string(from: d))"))
        }
        parts.append(loc("Saatler kaymışsa Zaman kaydırma ile düzeltebilirsin. Akış 6 saatte bir kendiliğinden yenilenir.",
                         "If times look off, fix them with Time shift. The guide refreshes itself every 6 hours."))
        return parts.joined(separator: "\n")
    }

    // MARK: - Cihaz ve anonim bildirim

    @AppStorage(Telemetry.nameKey) private var deviceName = ""
    @AppStorage(Telemetry.enabledKey) private var usageReport = true

    private var deviceSection: some View {
        Section {
            HStack {
                Label(loc("Cihaz adı", "Device name"), systemImage: "iphone")
                    .foregroundStyle(theme.text)
                Spacer()
                TextField(loc("İsteğe bağlı", "Optional"), text: $deviceName)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(theme.textDim)
                    .submitLabel(.done)
                    .onChange(of: deviceName) { v in
                        if v.count > 40 { deviceName = String(v.prefix(40)) }
                    }
            }
            .listRowBackground(theme.surface)

            HStack {
                Label(loc("Cihaz kimliği", "Device ID"), systemImage: "number")
                    .foregroundStyle(theme.text)
                Spacer()
                Text(String(Telemetry.deviceId.prefix(8)))
                    .font(.body.monospaced())
                    .foregroundStyle(theme.textDim)
                    .textSelection(.enabled)
            }
            .listRowBackground(theme.surface)

            Toggle(isOn: $usageReport) {
                Label(loc("Anonim kullanım bildirimi", "Anonymous usage report"), systemImage: "chart.bar")
                    .foregroundStyle(theme.text)
            }
            .tint(theme.accent)
            .listRowBackground(theme.surface)
        } header: {
            header(loc("Cihaz", "Device"))
        } footer: {
            Text(loc("Açıksa geliştiriciye yalnızca cihaz türü ve modeli, iOS ve uygulama sürümü, yazdıysan cihaz adı, uygulamayı açıp kapattığın saatler ve canlı/film/dizi için toplam izleme süresi gider. İzlediğin kanal, film ya da dizinin adı, liste bilgilerin ve konumun gönderilmez; IP adresi kaydedilmez. Verilerinin silinmesini istersen cihaz kimliğini mail@barisguresci.com.tr adresine yaz.",
                     "When on, only the device type and model, iOS and app version, the device name if you entered one, when you open and close the app, and total watching time for live/movies/series are sent to the developer. Channel, movie or series names, your list details and your location are never sent; IP addresses are not stored. To have your data deleted, email the device ID to mail@barisguresci.com.tr."))
                .foregroundStyle(theme.textDim)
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

            // "Açılışta son kanalı aç" açıkken yayın kapanınca bu sayfaya geçilir
            Picker(selection: $settings.startPage) {
                ForEach(StartPage.allCases) { Text($0.label).tag($0) }
            } label: {
                Label(loc("Açılış sayfası", "Start page"), systemImage: "house")
                    .foregroundStyle(theme.text)
            }
            .listRowBackground(theme.surface)

            Button {
                confirmClearCache = true
            } label: {
                HStack {
                    Label(loc("Önbelleği temizle ve listeyi yeniden indir", "Clear cache and re-download list"), systemImage: "trash")
                        .foregroundStyle(theme.text)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(store.cacheSize), countStyle: .file))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(theme.textDim)
                }
            }
            .disabled(store.loading)
            .listRowBackground(theme.surface)
            .confirmationDialog(loc("Önbellek temizlensin mi?", "Clear the cache?"), isPresented: $confirmClearCache, titleVisibility: .visible) {
                Button(loc("Temizle ve yeniden indir", "Clear and re-download"), role: .destructive) {
                    if let p = store.active { epg.clearCache(for: p) }
                    store.clearCacheAndReload()
                    epg.ensure(playlist: store.active, url: store.epgURL, channels: store.channels, force: true)
                }
                Button(loc("Vazgeç", "Cancel"), role: .cancel) {}
            } message: {
                Text(loc("Kanal, film ve dizi listelerinin kopyası, logolar ve yayın akışı silinip yeniden indirilir. Favoriler, kaldığın yerler ve kilitler silinmez.",
                         "Copies of channel, movie and series lists, logos and the guide are deleted and downloaded again. Favorites, resume positions and locks are kept."))
            }

            NavigationLink {
                StatsView()
            } label: {
                Label(loc("İzleme istatistikleri", "Watching statistics"), systemImage: "chart.bar.xaxis")
                    .foregroundStyle(theme.text)
            }
            .listRowBackground(theme.surface)

            Button {
                if let data = Backup.make() {
                    exportDoc = BackupDocument(data: data)
                    showExporter = true
                }
            } label: {
                Label(loc("Yedekle", "Back up"), systemImage: "square.and.arrow.up")
                    .foregroundStyle(theme.text)
            }
            .listRowBackground(theme.surface)
            .fileExporter(isPresented: $showExporter, document: exportDoc, contentType: .json,
                          defaultFilename: Backup.fileName) { result in
                switch result {
                case .success: backupMessage = loc("Yedek kaydedildi. Bu dosyada liste şifrelerin de var; kimseyle paylaşma.",
                                                   "Backup saved. It contains your list passwords; don't share it.")
                case .failure(let e): backupMessage = e.localizedDescription
                }
            }

            Button {
                confirmRestore = true
            } label: {
                Label(loc("Yedekten geri yükle", "Restore from backup"), systemImage: "square.and.arrow.down")
                    .foregroundStyle(theme.text)
            }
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
        } footer: {
            Text(loc("Kanallar ya da logolar güncel değilse veya liste hatalı görünüyorsa önbelleği temizleyin.\n\nYedekle: listeler, favoriler, kaldığın yerler, kilitler ve ayarlar tek dosyaya kaydedilir (Dosyalar, iCloud Drive vb.). Yeni telefona geçince ya da uygulamayı silip kurunca \"Yedekten geri yükle\" ile geri gelir. Dosyada liste şifrelerin de olduğu için kimseyle paylaşma.",
                     "If channels or logos look outdated or the list looks wrong, clear the cache.\n\nBack up: lists, favorites, resume positions, locks and settings are saved to one file (Files, iCloud Drive, etc.). Restore it on a new phone or after reinstalling. The file contains your list passwords, so don't share it."))
                .foregroundStyle(theme.textDim)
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
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1"
    }

    var body: some View {
        VStack(spacing: 0) {
            AboutIntro(version: loc("Sürüm \(version)", "Version \(version)"))
            VStack(alignment: .leading, spacing: 18) {
                Text(loc("iPhone için ücretsiz IPTV oynatıcı", "Free IPTV player for iPhone"))
                    .font(.headline)
                    .foregroundStyle(theme.text)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                badges
                VStack(alignment: .leading, spacing: 14) {
                    bullet("lock.shield.fill", loc("Liste adresin, kullanıcı adın ve şifren yalnızca bu cihazda saklanır. Hiçbir sunucuya gönderilmez.",
                                                   "Your list address, username and password are stored only on this device. They are never sent to any server."))
                    bullet("info.circle.fill", loc("Seyir IPTV hiçbir kanal, film veya dizi sunmaz. Yalnızca kendi servis sağlayıcından aldığın listeyi oynatır.",
                                                   "Seyir IPTV does not provide any channels, movies or series. It only plays the list you get from your own provider."))
                    bullet("gift.fill", loc("Tüm özellikler tamamen ücretsizdir. Kilitli özellik, abonelik veya ücretli sürüm yoktur.",
                                            "Every feature is completely free. No locked features, subscriptions or paid versions."))
                    bullet("film.fill", loc("Film ve dizi listeleri ile afişler servis sağlayıcından gelir. Oyuncu, fragman ve geniş görseller TMDB'den alınır. Bu ürün TMDB API'sini kullanır ancak TMDB tarafından onaylanmamış ya da sertifikalandırılmamıştır.",
                                            "Movie and series lists and posters come from your provider. Cast, trailers and wide images are provided by TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB."))
                    bullet("play.circle.fill", loc("Oynatma için VLCKit kullanılır (LGPL 2.1 lisanslı). Kaynak kodu: code.videolan.org/videolan/VLCKit",
                                                   "Playback uses VLCKit (licensed under LGPL 2.1). Source code: code.videolan.org/videolan/VLCKit"))
                }
            }
            .padding(20)
        }
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(LinearGradient(colors: [theme.accent.opacity(0.6), theme.accent2.opacity(0.15), .clear],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        )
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
                section(loc("Canlı kanal grupları", "Live channel groups"), kind: .live, groups: store.arrangedGroups(.live))
                section(loc("Film grupları", "Movie groups"), kind: .vod, groups: store.arrangedGroups(.vod))
                section(loc("Dizi grupları", "Series groups"), kind: .ser, groups: store.arrangedGroups(.ser))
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

// MARK: - Hatırlatıcılar

@MainActor
struct RemindersView: View {
    @ObservedObject private var reminders = ReminderStore.shared
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            if reminders.items.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "bell")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(theme.accent)
                    Text(loc("Hatırlatıcı yok", "No reminders"))
                        .font(.headline)
                        .foregroundStyle(theme.text)
                    Text(loc("Yayın akışında bir programın yanındaki zile bas; başlamadan 5 dakika önce bildirim gelir.",
                             "Tap the bell next to a program in the guide; you'll be notified 5 minutes before it starts."))
                        .font(.subheadline)
                        .foregroundStyle(theme.textDim)
                        .multilineTextAlignment(.center)
                }
                .padding(32)
            } else {
                List {
                    ForEach(reminders.items) { r in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(r.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.text)
                            Text("\(r.channelName) · \(dayClock(r.start))")
                                .font(.caption)
                                .foregroundStyle(theme.textDim)
                        }
                        .listRowBackground(theme.surface)
                        .swipeActions {
                            Button(role: .destructive) { reminders.remove(r) } label: {
                                Label(loc("Sil", "Delete"), systemImage: "trash")
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle(loc("Hatırlatıcılarım", "My reminders"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reminders.prune() }
    }

    private func dayClock(_ t: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: Lang.current == "en" ? "en_GB" : "tr_TR")
        f.dateFormat = "d MMM EEE HH:mm"
        return f.string(from: Date(timeIntervalSince1970: t))
    }
}
