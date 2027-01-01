import SwiftUI
import AVFoundation

@main
struct SeyirApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings = AppSettings()
    @StateObject private var store = AppStore()
    @StateObject private var lock = LockManager()
    @StateObject private var pro = ProStore()
    @StateObject private var epg = EPGStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Sessiz anahtarı açıkken de ses gelsin
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        // Kanal logoları için önbellek
        URLCache.shared = URLCache(memoryCapacity: 40 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024, directory: nil)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(store)
                .environmentObject(lock)
                .environmentObject(pro)
                .environmentObject(epg)
                .onAppear { Telemetry.shared.sessionStart() }
        }
        .onChange(of: scenePhase) { phase in
            // Uygulama arka plana geçince kilit her durumda kapanır
            if phase == .background {
                lock.lockNow()
                Telemetry.shared.sessionEnd()
                AnnouncementCenter.scheduleBackgroundCheck()
            } else if phase == .active {
                Telemetry.shared.sessionStart()
                AnnouncementCenter.shared.check()
                // Ayarlardan izin kapatılıp dönüldüyse de fark etsin (24 saat / 5 kez sınırı geçerli)
                if store.active != nil { Task { await AnnouncementCenter.shared.checkPermission() } }
            }
        }
    }
}

@MainActor
struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let theme = settings.theme
        ZStack {
            theme.background.ignoresSafeArea()
            if store.playlists.isEmpty {
                WelcomeView()
            } else {
                MainTabs()
            }
        }
        .environment(\.theme, theme)
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .tint(theme.accent)
        .task {
            SeyirShortcuts.updateAppShortcutParameters()
            // Ekran görüntüsü kipi (yalnız simülatörde, açılış parametresiyle): -uiDemo YES → demo listesini ekle
            if UserDefaults.standard.bool(forKey: "uiDemo") && store.playlists.isEmpty {
                var p = Playlist(name: "Demo", kind: .m3u, server: AppStore.demoURL)
#if DEBUG
                // Deneme: -uiXtream http://127.0.0.1:8099
                if let s = UserDefaults.standard.string(forKey: "uiXtream") {
                    p = Playlist(name: "Deneme", kind: .xtream, server: s, username: "u", password: "p")
                }
#endif
                if let r = try? await AppStore.fetch(p) {
                    store.add(p, library: r.library, account: r.account)
                }
            }
        }
        // Dil ya da tema değişince bütün metinler yeniden çizilsin
        .id(settings.lang + "|" + theme.id)
    }
}

@MainActor
struct MainTabs: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var epg: EPGStore

    /// Liste, kanal sayısı ya da ayar değişince yayın akışı yeniden denenir
    private var epgKey: String {
        "\(store.activeId ?? "")|\(store.epgURL ?? "")|\(store.channels.count)|\(settings.epgEnabled)"
    }
    @Environment(\.theme) private var theme

    var body: some View {
        TabView(selection: $settings.tab) {
            LiveView()
                .tabItem { Label(loc("Canlı", "Live"), systemImage: "dot.radiowaves.left.and.right") }
                .tag(0)
            Group {
                if pro.isPro { LibraryView(kind: .vod) } else { ProTeaserView(kind: .vod) }
            }
            .tabItem { Label(loc("Filmler", "Movies"), systemImage: "film") }
            .tag(1)
            Group {
                if pro.isPro { LibraryView(kind: .ser) } else { ProTeaserView(kind: .ser) }
            }
            .tabItem { Label(loc("Diziler", "Series"), systemImage: "play.rectangle.on.rectangle") }
            .tag(2)
            FavoritesView()
                .tabItem { Label(loc("Favoriler", "Favorites"), systemImage: "star.fill") }
                .tag(4)
            SettingsView()
                .tabItem { Label(loc("Ayarlar", "Settings"), systemImage: "gearshape") }
                .tag(3)
        }
        .onAppear {
            // Ekran görüntüsü kipi: -uiTab N
            if UserDefaults.standard.object(forKey: "uiTab") != nil {
                settings.tab = UserDefaults.standard.integer(forKey: "uiTab")
            }
        }
        .onReceive(NotificationRouter.shared.$openChannel) { t in
            if t != nil { settings.tab = 0 }
        }
        .task(id: epgKey) {
            guard !store.channels.isEmpty else { return }
            epg.ensure(playlist: store.active, url: store.epgURL, channels: store.channels)
        }
        // Panelden gönderilen duyuru / yeni sürüm kartı
        .overlay { AnnouncementOverlay() }
        .task {
            // Liste eklendiyse bildirim iznini bir kez sor; açıkken 30 dakikada bir duyuru kontrolü
            if store.active != nil { await AnnouncementCenter.shared.checkPermission() }
            while !Task.isCancelled {
                AnnouncementCenter.shared.check(force: true)
                try? await Task.sleep(nanoseconds: 30 * 60 * 1_000_000_000)
            }
        }
    }
}
